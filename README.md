## Pokemon Rejuvenation Damage Calculator Mod [WIP]
<img width="513" height="386" alt="Screenshot_20261217_214647" src="https://github.com/user-attachments/assets/e212e500-df92-4386-9cbb-0ee3a6fefe9e" />

<img width="513" height="386" alt="Screenshot_20261217_214655" src="https://github.com/user-attachments/assets/8da20e8b-7b3c-485f-a6dd-0217aa998c9a" />

### Description
Built in damage calculator mod for Pokemon Rejuvenation v14. 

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
5. toggling megas should change stats of pokemon and update calculations
6. bug where fainted pokemon don't get an empty hp bar 
7. some labels are too big (single) - rotating text 
8. maybe change color crit -> orange? since when pokemon is low their hp becomes red too and add outline to make it look consistent with the rest of the bar
9. show healing moves
