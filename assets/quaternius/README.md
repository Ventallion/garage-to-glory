# Quaternius people (placeholders)

Low-poly animated people by [Quaternius](https://quaternius.com), licensed **CC0 1.0** (public domain): see `people/License_men.txt` and `people/License_women.txt`, which came with the packs. No credit is required, but Quaternius is credited here anyway.

These are placeholders until the final character art and character creator exist.

## Files (`people/`)

| Model | Outfit |
| --- | --- |
| Male_Casual, Smooth_Male_Casual | T-shirt and jacket |
| Male_LongSleeve, Smooth_Male_LongSleeve | Long-sleeve top |
| Male_Shirt, Smooth_Male_Shirt | Shirt |
| Male_Suit, Smooth_Male_Suit | Suit and tie |
| Female_Alternative, Smooth_Female_Alternative | Alternative style |
| Female_Casual, Smooth_Female_Casual | Casual |
| Female_Dress, Smooth_Female_Dress | Dress |
| Female_TankTop, Smooth_Female_TankTop | Tank top |

"Smooth" versions are more rounded (about 8,800 triangles against 1,900 for the plain ones). Only the FBX files are kept here; the packs also came with OBJ and Blender files.

## Notes for using them in Godot

- The models are about 3x human size: the garage scales them by 0.34.
- Each file has these animations: Clapping, Death, Idle, Jump, Punch, Run, RunningJump, Sitting, Standing, SwordSlash, Walk (named `HumanArmature|Man_*` or `HumanArmature|Female_*`).
- The legs use inverse kinematics in Blender: the animations move the `Foot` and `PoleTarget` bones. `garage_view.gd` adds a `TwoBoneIK3D` per person so the legs bend.
- Sitting sits down in the first 0.33 s and then holds the pose; it moves the hips about 25 cm back.
