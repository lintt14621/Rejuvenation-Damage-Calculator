## Pokemon Rejuvenation Damage Calculator Mod [WIP]
<img width="511" height="385" alt="Screenshot_20261219_011814" src="https://github.com/user-attachments/assets/f37b0f76-47b3-4047-9c02-966bd3e061aa" />

<img width="511" height="385" alt="Screenshot_20261219_011620" src="https://github.com/user-attachments/assets/a9740ff8-43f8-4e8f-9a8e-c1a58ce137d8" />

<img width="511" height="385" alt="Screenshot_20261219_011641" src="https://github.com/user-attachments/assets/18227752-e8f0-4294-a246-6a4febe5063d" />

### Description
Built in damage calculator mod for Pokemon Rejuvenation v14. 

This mod does not predict enemy moves. By default, it displays the move that does the most damage. 

If an enemy has Mega/Z move, it assumes that it will use it. This can be adjusted in the controls/settings.

Uses the games existing code to calculate the damage (pbCalcDamage in Scripts/Battle_Move.rb)

### How to use
1. download from releases and unzip.
2. place Mods folder in Rejuvenation-14.0/patch/ (Rejuvenation-14.0-[linux/windows/mac]/patch/Mods)

### Controls
E -> Toggle Crit

Shift E -> Toggle enemy mega/z for incoming damage

R -> Cycle through enemy moves for incoming damage 

Shift + R -> Cycle backwards through enemy moves

Hold R -> Reset to default: enemy's strongest move or hides incoming attack preview (see hide incoming option)

### Options
Damage Calculator -> Enable or Disable the mod

Damage Preview -> Choose to enable only incoming or outgoing attack previews

Sync Incoming (for double battles only) -> By default, the first incoming enemy attack is their strongest move against your pokemon. In doubles, this could be different for each ally. Enabling sync forces both allies to preview the same move (the one that does the most damage).

Hide Incoming -> Hides the first incoming attack so an incoming preview is only shown after the user cycles through by pressing R.

Enemy Mega/Z -> By default, the incoming enemy attack calculation always assumes the enemy uses their mega/z if they have it. Turn this off to avoid spoilers.

### notes
1. The calculator factors in current battle conditions so some calculations may be inaccurate. For example, if an enemy uses reflect before you attack the calculation may be inaccurate.
2. Dynamic moves like Metronome, Helping Hand, or Counter does not show up in the calculations

### todo/bugs
3. Add nature power/mirrormove
3. During playtest, some previews involving crest pokemon behaved strangely 
4. fly/dive is weird
5. possible feature if mouse works: when hovering hp bar, add small dialogue box that reads like showdown calculator (98.4 - 117.1%) -- 87.5% chance to OHKO or something
6. harsh sun doesnt seem like it works or at least a field + sun doesnt work 
