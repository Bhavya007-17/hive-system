"""
Stress tests for rosbridge_library 2.7.1's action-goal client (SendGoal.send_goal), patched or not.

Modelled on rosbridge_suite's test/internal/services/test_stress_service_clients.py (2.7.1): a local action server,
N threads that each send a goal and finish while a SingleThreadedExecutor spins the node on its own thread (as
rosbridge_websocket runs it: use_events_executor false, the launch default), a short sys.setswitchinterval, and the
executor probed for health afterwards.

The failure seen on the fleet's :9090 rosbridge (hive-agent KNOWN_FLAKES 2026-11-28 and 2026-11-29) is
``TypeError: Object of type 'NoneType' is not an instance of 'capsule'`` raised in a goal's own thread, for the
second of two ExecuteSkill goals sent at once by the first stage of a mission on a freshly started fleet.
test_first_use_goals_at_once reproduces it: stock 2.7.1 constructs each ActionClient on its goal's thread, and the
rosidl metaclass of an action sets the action's _TYPE_SUPPORT before it imports its nested SendGoal / GetResult /
FeedbackMessage type supports, so a second thread passes rclpy's check_for_type_support and sends its goal request
while SendGoal_Request's _CONVERT_FROM_PY is still None. A type support is imported once per process, so every round
is a fresh client process (the server runs in another process and is never restarted). The patch
(patches/rosbridge/action-client-on-executor.patch) constructs and destroys the client on the executor
(internal/executor_helpers.py, upstream #1255), which serializes the construction and so the import.

The in-process tests keep the type support warm and hammer the client lifecycle itself: they guard the patched
path (no lost goal, no deadlock in run_on_executor, a healthy executor) rather than reproduce the field failure.

Which rosbridge_library runs is whatever is first on PYTHONPATH; tests/rosbridge/stress.sh {stock|overlay} sets it and
checks the path this module prints. Domain HIVE_STRESS_DOMAIN (default 64). Ported from hive-agent A12's first attempt
(a12-rosbridge-pin, f1a6fc1). Run by tests/rosbridge/stress.sh only: it is red
on stock by design and needs ROS sourced.

  tests/rosbridge/stress.sh stock      # red: first-use goals raise the TypeError
  tests/rosbridge/stress.sh overlay    # green, after scripts/rosbridge_build.sh
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import threading
import time
import unittest
from typing import Any

ACTION_TYPE = "example_interfaces/action/Fibonacci"
SWITCH_INTERVAL_S = 1e-6  # the interpreter switches threads far more often than its 5 ms default
GOAL_TIMEOUT_S = 20.0
STRESS_DOMAIN = int(os.environ.get("HIVE_STRESS_DOMAIN", "64"))
FIRST_USE_ROUNDS = int(os.environ.get("HIVE_STRESS_ROUNDS", "40"))
FIRST_USE_GOALS = 4  # goals per round, each to its own server (the field had two: camera_01 and lidar_01)
SERVER_QOS_DEPTH = 100  # a burst of N goals at one server must not overflow its request readers (depth 10)


def _library_path() -> str:
    import rosbridge_library

    return os.path.dirname(rosbridge_library.__file__)


def _server_qos() -> dict[str, Any]:
    from rclpy.qos import QoSProfile

    return {
        "goal_service_qos_profile": QoSProfile(depth=SERVER_QOS_DEPTH),
        "result_service_qos_profile": QoSProfile(depth=SERVER_QOS_DEPTH),
        "cancel_service_qos_profile": QoSProfile(depth=SERVER_QOS_DEPTH),
    }


def _execute(goal_handle: Any) -> Any:
    from example_interfaces.action import Fibonacci

    goal_handle.succeed()
    result = Fibonacci.Result()
    result.sequence = [0, 1][: max(0, goal_handle.request.order)]
    return result


def _serve(names: list[str]) -> None:
    """--serve NAME...: one Fibonacci action server per name, then spin until killed."""
    import rclpy
    from example_interfaces.action import Fibonacci
    from rclpy.action import ActionServer
    from rclpy.executors import SingleThreadedExecutor
    from rclpy.node import Node

    rclpy.init(domain_id=STRESS_DOMAIN)
    node = Node("stress_first_use_server")
    servers = [ActionServer(node, Fibonacci, name, _execute, **_server_qos()) for name in names]
    print(f"ready {len(servers)}", flush=True)
    executor = SingleThreadedExecutor()
    executor.add_node(node)
    executor.spin()


def _first_use_client(names: list[str]) -> None:
    """--first-use-client NAME...: a fresh process sends its first goals of the type, one per name, at once."""
    sys.setswitchinterval(SWITCH_INTERVAL_S)
    import rclpy
    from example_interfaces.action import Fibonacci
    from rclpy.executors import SingleThreadedExecutor
    from rclpy.node import Node
    from rosbridge_library.internal import actions

    rclpy.init(domain_id=STRESS_DOMAIN)
    node = Node("stress_first_use_client")
    executor = SingleThreadedExecutor()
    executor.add_node(node)
    executor_errors: list[str] = []

    def spin() -> None:
        while True:
            try:
                executor.spin_once(timeout_sec=0.05)
            except Exception as exc:  # noqa: BLE001 - every executor error is a finding
                executor_errors.append(repr(exc))

    threading.Thread(target=spin, daemon=True).start()
    # Wait for the servers in the graph (names only: nothing here imports the action's type support).
    wanted = {name + "/_action/send_goal" for name in names}
    deadline = time.monotonic() + 10.0
    while time.monotonic() < deadline and not wanted <= {s for s, _ in node.get_service_names_and_types()}:
        time.sleep(0.02)
    fresh = type(Fibonacci)._TYPE_SUPPORT is None
    outcomes: dict[str, str] = {}
    barrier = threading.Barrier(len(names))

    def goal(name: str) -> None:
        barrier.wait(timeout=5)
        try:
            actions.SendGoal(server_timeout_time=5.0).send_goal(node, name, ACTION_TYPE, {"order": 2})
            outcomes[name] = "ok"
        except Exception as exc:  # noqa: BLE001 - every failure is the finding
            outcomes[name] = f"{type(exc).__name__}: {exc}"

    threads = [threading.Thread(target=goal, args=(name,), daemon=True) for name in names]
    for t in threads:
        t.start()
    for t in threads:
        t.join(timeout=GOAL_TIMEOUT_S)
    for name in names:
        outcomes.setdefault(name, "no result")
    print(
        json.dumps(
            {"lib": _library_path(), "fresh": fresh, "goals": outcomes, "executor_errors": executor_errors[:3]}
        ),
        flush=True,
    )
    os._exit(0)  # the goal threads of a failed round may never return; teardown is not under test


class TestFirstUseConcurrentGoals(unittest.TestCase):
    """A fresh rosbridge's first goals of an action type, sent at once to several servers: the field failure."""

    server: subprocess.Popen

    @classmethod
    def setUpClass(cls) -> None:
        cls.env = {**os.environ, "ROS_DOMAIN_ID": str(STRESS_DOMAIN)}
        cls.names = [f"/stress_robot_{i}/fibonacci" for i in range(FIRST_USE_GOALS)]
        cls.server = subprocess.Popen(
            [sys.executable, __file__, "--serve", *cls.names],
            env=cls.env,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            start_new_session=True,
        )
        line = cls.server.stdout.readline() if cls.server.stdout else ""
        if not line.startswith("ready"):
            cls.server.kill()
            raise RuntimeError(f"the action server did not start: {line!r}")

    @classmethod
    def tearDownClass(cls) -> None:
        cls.server.terminate()
        try:
            cls.server.wait(timeout=10)
        except subprocess.TimeoutExpired:
            cls.server.kill()

    def test_first_use_goals_at_once(self) -> None:
        failures: list[str] = []
        library = _library_path()
        for round_no in range(FIRST_USE_ROUNDS):
            proc = subprocess.run(
                [sys.executable, __file__, "--first-use-client", *self.names],
                env=self.env,
                capture_output=True,
                text=True,
                timeout=GOAL_TIMEOUT_S + 20,
                check=False,
            )
            lines = [ln for ln in proc.stdout.splitlines() if ln.startswith("{")]
            self.assertTrue(lines, f"round {round_no}: no report (rc {proc.returncode}): {proc.stderr[-400:]}")
            report = json.loads(lines[-1])
            self.assertEqual(report["lib"], library, "the client process imported another rosbridge_library")
            self.assertTrue(report["fresh"], f"round {round_no}: the type support was imported before the goals")
            failures += [f"round {round_no} {name}: {out}" for name, out in report["goals"].items() if out != "ok"]
            failures += [f"round {round_no} executor: {err}" for err in report["executor_errors"]]
        total = FIRST_USE_ROUNDS * FIRST_USE_GOALS
        print(f"first-use goals: {total - len(failures)} of {total} ok ({library})", file=sys.stderr)
        self.assertEqual(failures, [], f"{len(failures)} of {total} first-use goals failed: {failures[:4]}")


class TestStressActionClients(unittest.TestCase):
    """Hammer the action-goal client lifecycle from many worker threads (type support warm)."""

    def setUp(self) -> None:
        import rclpy
        from example_interfaces.action import Fibonacci
        from rclpy.action import ActionServer
        from rclpy.executors import SingleThreadedExecutor
        from rclpy.node import Node

        self._old_switch = sys.getswitchinterval()
        sys.setswitchinterval(SWITCH_INTERVAL_S)
        rclpy.init(domain_id=STRESS_DOMAIN)
        self.executor = SingleThreadedExecutor()
        self.node = Node("test_stress_action_clients")
        self.action_name = "/" + self.node.get_name() + "/fibonacci"
        self.server = ActionServer(self.node, Fibonacci, self.action_name, _execute, **_server_qos())
        self.executor.add_node(self.node)

        self.executor_errors: list[BaseException] = []
        self._stop_spinning = threading.Event()
        self.exec_thread = threading.Thread(target=self._spin_executor, daemon=True)
        self.exec_thread.start()

    def _spin_executor(self) -> None:
        while not self._stop_spinning.is_set():
            try:
                self.executor.spin_once(timeout_sec=0.05)
            except Exception as exc:  # noqa: BLE001 - keep spinning, record it
                self.executor_errors.append(exc)

    def tearDown(self) -> None:
        import rclpy

        self._stop_spinning.set()
        self.exec_thread.join(timeout=10)
        self.server.destroy()
        self.executor.remove_node(self.node)
        self.node.destroy_node()
        self.executor.shutdown()
        rclpy.shutdown()
        sys.setswitchinterval(self._old_switch)

    def _assert_executor_healthy(self) -> None:
        self.assertTrue(self.exec_thread.is_alive(), "Executor thread died")
        self.assertEqual(
            self.executor_errors,
            [],
            f"Executor raised {len(self.executor_errors)} error(s): {self.executor_errors[:5]}",
        )

    def _assert_executor_functional(self, msg: str = "Executor cannot process tasks") -> None:
        done = threading.Event()
        self.executor.create_task(done.set)
        self.assertTrue(done.wait(timeout=5), msg)

    def _goal_collecting_errors(self, errors: list[BaseException], successes: list[dict[str, Any]]) -> None:
        """One goal as rosbridge's send_action_goal thread sends it: a fresh SendGoal, its result or its error."""
        from rosbridge_library.internal import actions

        try:
            result = actions.SendGoal(server_timeout_time=5.0).send_goal(
                self.node, self.action_name, ACTION_TYPE, {"order": 2}
            )
        except Exception as exc:  # noqa: BLE001 - every failure is the finding
            errors.append(exc)
            return
        successes.append(result)

    @staticmethod
    def _join_all(threads: list[threading.Thread], deadline: float) -> list[threading.Thread]:
        """Join against one shared deadline (a lost goal must not cost GOAL_TIMEOUT_S per thread); the hung ones."""
        for t in threads:
            t.join(timeout=max(0.0, deadline - time.monotonic()))
        return [t for t in threads if t.is_alive()]

    def _run_threads(self, threads: list[threading.Thread]) -> None:
        for t in threads:
            t.start()
        hung = self._join_all(threads, time.monotonic() + GOAL_TIMEOUT_S)
        self.assertEqual(len(hung), 0, f"{len(hung)} of {len(threads)} goal(s) never got a result")

    def test_concurrent_goal_pairs(self) -> None:
        """50 rounds of two goals sent at the same instant: the Executive's first stage on two robots."""
        rounds = 50
        errors: list[BaseException] = []
        successes: list[dict[str, Any]] = []
        for _ in range(rounds):
            barrier = threading.Barrier(2)

            def worker(barrier: threading.Barrier = barrier) -> None:
                barrier.wait(timeout=10)
                self._goal_collecting_errors(errors, successes)

            self._run_threads([threading.Thread(target=worker, daemon=True) for _ in range(2)])
        self.assertEqual(errors, [], f"{len(errors)} of {2 * rounds} goals raised: {errors[:5]}")
        self.assertEqual(len(successes), 2 * rounds)
        self._assert_executor_healthy()
        self._assert_executor_functional("Executor died after concurrent goal pairs")

    def test_many_parallel_goals(self) -> None:
        """40 goals run concurrently against the same action server."""
        num_goals = 40
        errors: list[BaseException] = []
        successes: list[dict[str, Any]] = []
        self._run_threads(
            [
                threading.Thread(target=self._goal_collecting_errors, args=(errors, successes), daemon=True)
                for _ in range(num_goals)
            ]
        )
        self.assertEqual(errors, [], f"{len(errors)} of {num_goals} goals raised: {errors[:5]}")
        self.assertEqual(len(successes), num_goals)
        self._assert_executor_healthy()
        self._assert_executor_functional("Executor died after parallel goals")

    def test_interleaved_waves_of_goals(self) -> None:
        """Each wave starts before the previous one has finished tearing down its clients."""
        wave_size = 10
        waves = 10
        errors: list[BaseException] = []
        successes: list[dict[str, Any]] = []
        prev_threads: list[threading.Thread] = []
        hung: list[threading.Thread] = []
        for _ in range(waves):
            new_threads = [
                threading.Thread(target=self._goal_collecting_errors, args=(errors, successes), daemon=True)
                for _ in range(wave_size)
            ]
            for t in new_threads:
                t.start()
            time.sleep(0.05)  # the previous wave is mid-teardown when this one starts
            hung += self._join_all(prev_threads, time.monotonic() + GOAL_TIMEOUT_S)
            prev_threads = new_threads
        hung += self._join_all(prev_threads, time.monotonic() + GOAL_TIMEOUT_S)
        self.assertEqual(len(hung), 0, f"{len(hung)} of {wave_size * waves} goal(s) never got a result")
        self.assertEqual(errors, [], f"{len(errors)} of {wave_size * waves} goals raised: {errors[:5]}")
        self.assertEqual(len(successes), wave_size * waves)
        self._assert_executor_healthy()
        self._assert_executor_functional("Executor died after interleaved waves")


if __name__ == "__main__":
    if sys.argv[1:2] == ["--serve"]:
        _serve(sys.argv[2:])
    elif sys.argv[1:2] == ["--first-use-client"]:
        _first_use_client(sys.argv[2:])
    else:
        print(f"rosbridge_library under test: {_library_path()}", file=sys.stderr)
        unittest.main()
