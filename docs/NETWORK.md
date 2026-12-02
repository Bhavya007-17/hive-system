# Network: the real cars

What each car's Pi and each machine that drives it need. Hive's `src/hive/docs/robot-setup.md` is the long form
(the Pi steps, the Windows notes, the hardware checklist); this page is the workspace's summary of it, with the
desktop added.

Placeholders (do not commit real addresses): `<laptop-ip>`, `<desktop-ip>`, `<camera-car-ip>`, `<lidar-car-ip>`,
`<gripper-car-ip>`.

## Domains and DDS ports

Each car has its own `ROS_DOMAIN_ID`, so cars that reuse topic names (`/cmd_vel`) never hear each other. DDS ports
move with the domain: `7400 + 250 * domain`, up to 250 ports from that base.

| Car | Domain | UDP ports |
|---|---|---|
| Camera car | 42 | 17900-18149 |
| LiDAR car | 43 | 18150-18399 |
| Gripper car | 44 | 18400-18649 |

The three ranges are contiguous: 17900-18649 covers all three.

## On each Pi

1. `ROS_DOMAIN_ID` = the car's domain, in whatever starts its launch file.
2. `ROS_STATIC_PEERS` lists every machine that drives the car, `;`-separated. Since S4 (`docs/DESKTOP.md`) that is
   the desktop alone; add `;<laptop-ip>` only if the laptop drives the cars again:

   ```bash
   export ROS_STATIC_PEERS='<desktop-ip>'
   ```

3. One `ufw` rule per machine IP, each for the car's own range (camera car shown; the laptop's rule only with the
   laptop in `ROS_STATIC_PEERS`):

   ```bash
   sudo ufw allow from <desktop-ip> proto udp to any port 17900:18149
   ```

4. Restart the launch file so it takes the new environment.

## On each machine that drives a car

- hive-agent reaches a car with `ROS_AUTOMATIC_DISCOVERY_RANGE=LOCALHOST` and `ROS_STATIC_PEERS=<car ip>`
  (`src/agent/scripts/ros_env.sh`, from `fleet.desktop.yaml`); Hive's backend does the same per robot.
- **A WSL machine** (ROS 2 inside WSL2, mirrored networking) filters inbound traffic with the Hyper-V firewall, not
  the Windows Firewall. In an elevated PowerShell on that machine:

  ```powershell
  New-NetFirewallHyperVRule -Name "Hive-ROS2-DDS-from-cars" `
    -DisplayName "Hive ROS 2 DDS from cars" `
    -Direction Inbound -Action Allow -Protocol UDP `
    -VMCreatorId "{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}" `
    -LocalPorts 17900-18649 `
    -RemoteAddresses <camera-car-ip>,<lidar-car-ip>,<gripper-car-ip>
  ```

  `{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}` is the WSL VM creator ID. An existing rule is changed with
  `Set-NetFirewallHyperVRule -Name <rule> -LocalPorts ... -RemoteAddresses ...`.

## Reserve the IPs

A `ufw allow from <ip>` rule, a `ROS_STATIC_PEERS` entry and the Hyper-V rule each match one address. A machine or a
car that comes back with another DHCP address is silently cut off ("no nodes answered") until every rule naming it is
updated. Reserve the address of every Pi, the laptop and the desktop on the router.

## One driver per car

**The Hive app and a hive-agent fleet never drive the same car.** A car connected in the Hive app is a second
`/cmd_vel` publisher in that car's domain; hive-agent's cmd guard then goes silent (mode override: it publishes
nothing and drops the motion it was running) and the agent refuses every goal for that car with `manual_override`
until the car is disconnected in the app. Disconnect a car in the Hive app before an agent fleet uses it, and do not
connect it while the fleet runs.
