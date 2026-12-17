# Pass-Through Embodiment (PTE)

## Desktop setup

Install **Godot 4.7.2**, import `project.godot`, and press **F5**. No headset is required.

## Meta Quest 3 setup

For headset deployment, you also need OpenJDK 17, the Android SDK with Platform Tools, and a USB data cable. On Windows, install the Meta ADB driver.

1. In Godot, set the Java and Android SDK paths under **Editor Settings → Export → Android**.
2. Install the Godot 4.7.2 export templates under **Editor → Manage Export Templates**.
3. Select **Project → Install Android Build Template**.
4. Enable Developer Mode on the Quest, connect it via USB, and accept the USB debugging prompt.
5. In Godot, select **Remote Deploy** and choose your Quest 3.
