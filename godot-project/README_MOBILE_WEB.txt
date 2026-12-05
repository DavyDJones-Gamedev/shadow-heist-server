SHADOW HEIST — MOBILE + WEB PREPARATION
======================================

Engine target: Godot 4.7.x

Changes included:
- Added an on-screen virtual movement joystick for mobile builds.
- Added touch aiming/firing by holding on the right side of the play area.
- Added touch buttons for Use, Reload, Sneak, Decoy, Smoke, Medkit and vehicle/body interaction.
- Added touch input for the hacking minigame (direction sequence, wire rows, bit toggles and virus node).
- Kept the original keyboard and mouse input actions.
- Switched the project renderer to Compatibility, which is the renderer to use for Godot HTML5 exports.
- In Web builds, the Host button starts a local offline campaign. The ENet Join/Host multiplayer flow is not available in browsers.

Important limitations:
- Browser multiplayer is not implemented. Godot's ENet/UDP multiplayer transport does not work in normal browser exports; online multiplayer would need a WebSocket-based networking implementation and a compatible server.
- This project has not been run through the Godot editor/exporter in this environment because a Godot executable is not installed here. Open it in Godot 4.7.2, let it import, and run a desktop test before exporting.
- Mobile controls are enabled on mobile platform builds (Android/iOS and mobile web feature tags). Test on an actual phone and adjust control sizes/positions if your target device needs it.

To open:
1. Extract this ZIP.
2. Open the extracted folder in Godot 4.7.2 using project.godot.
3. Let Godot finish importing resources.
4. Run the project (F6/F5) and test desktop controls.
5. For browser publishing, install the Godot Web export template and create a Web export preset.
6. For Android/iOS, create the matching export preset and test on device.

Main game scene: main.tscn
Main script: main.gd
