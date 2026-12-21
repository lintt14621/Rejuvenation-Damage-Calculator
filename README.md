## Pokemon Rejuvenation Damage Calculator Mod [WIP]
<img width="511" height="385" alt="Screenshot_20261219_011814" src="https://github.com/user-attachments/assets/f37b0f76-47b3-4047-9c02-966bd3e061aa" />

<img width="511" height="385" alt="Screenshot_20261219_011620" src="https://github.com/user-attachments/assets/a9740ff8-43f8-4e8f-9a8e-c1a58ce137d8" />

<img width="511" height="385" alt="Screenshot_20261219_011641" src="https://github.com/user-attachments/assets/18227752-e8f0-4294-a246-6a4febe5063d" />

### Description
Built in damage calculator mod for Pokemon Rejuvenation v14. 

This mod does not predict enemy moves. By default, it displays the move that does the most damage and if an enemy can Mega/Z move, it assumes that it will. This can be adjusted in the controls/settings.

Uses the games existing code to calculate the damage (pbCalcDamage in Scripts/Battle_Move.rb)

### How to use
place Mods folder in Rejuvenation-14.0/patch/

### Controls
E -> Toggle Crit

R -> Cycle through enemy moves for incoming damage 

Shift + R -> Cycle backwards through enemy moves

Hold R -> Reset to default: enemy's strongest move or hides incoming attack preview (see hide incoming option)

### Options
Damage Calculator -> Enable or Disable the mod

Damage Preview -> Choose to enable only incoming or outgoing attack previews

Sync Incoming (for double battles only) -> By default, the first incoming enemy attack is their strongest move against your pokemon. In doubles, this could be different for each ally. Enabling sync forces both allies to preview the same move (the one that does the most damage).

Hide Incoming -> Hides the first incoming attack so an incoming preview is only shown after the user cycles through by pressing R.

### TODO
1. incoming mega update stat shift E toggle enemy mega/z maybe option to make default non toggled to avoid spoiling enemy item
2. incoming z move is not previewed
3. if a move will fail, calc should display nothing (fake out, etc)
4. hovering protect, etc should set incoming damage to 0
5. show healing moves
6. when showing team damage preview, take into account which slot its switching into, could be important for friend guard, etc

### design considerations and notes
1. Toggling mega updates the stats and abilities for the calculator but does not update weather conditions. The damage preview for a fire type move by Mega charizard Y is not going to factor in the sun. should weather be included in the preview?
2. keeping singles enemy move label next to hp number looks better imo but theres less space so a lot of moves gets cut off. Keeping it above hp bar resolves this issue but doesn't look as clean i think. rotating text a possible solution and reducing size made the resolution really bad so shouldn't do that. An easy solution is to only display move names and use shorter names for some moves (Super U.M.D Move instead of Super Ultra Mega Death Move). Reminder if moving label back: x is bar_x + 4 and y is 78

### things to test
1. revival blessing
