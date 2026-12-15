# Overlook 3D

Open the repository's [project.godot](../../project.godot) in Godot 4.8. In UI Studio, open [overlook.gdui](overlook.gdui), select **1280 × 720**, and choose **Interact**. Open [Overlook3D.tscn](Overlook3D.tscn) and press **F6** to run the same scene. F5 still runs the original 2D example.

- Raise **Wind speed** from 0 to 90. Watch the branches in the foreground, then the treetops along the far shore. The same wind moves the clouds and ripples. Camera drift and bird flight continue in calm weather.
- Try **Last light**, **Blue hour**, and **Clear morning** from the preview menu. The time slider advances in 15-minute steps.
- Change **Landscape seed** to rebuild the mountains and forest. The lookout stays on a fixed ledge. Restoring a seed reproduces the terrain and tree positions.

The sample generates its geometry, sky, water, and controls without external artwork. A second camera renders the reflected landscape at half resolution. Two MultiMesh batches use detailed branches near the camera and simpler crowns in the distance.

The project enables [a preview plugin](preview.gd) just for this document. It adds the sample renderer to the Landscape container. UI Studio's normal rule against running document scripts in previews still applies. When the game runs, [overlook.gd](overlook.gd) adds the same renderer.
