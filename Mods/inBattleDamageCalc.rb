# this file handles the in battle built in damage preview
# It includes the outgoing damage preview, incoming damage preview, and party switch menu damage preview

module InBattleDamageCalc
  class << self
    attr_accessor :preview_range  # for double battles, store multiple damage ranges
    attr_accessor :show_crit
    attr_accessor :incoming_range # preview range for incoming attack
    attr_accessor :incoming_label # label of incoming move
    attr_accessor :enemy_move_idx # enemy move thats being displayed, starts at their strongest 
    attr_accessor :key_hold_frames # how many frames a key (R) is held
    attr_accessor :key_held_reset
    attr_accessor :last_attacker # for doubles selection
    attr_accessor :last_move # for doubles selection
    attr_accessor :target # doubles
    attr_accessor :last_target # doubles
    attr_accessor :overall_max_idx # overall max damage incoming against active party idx
    attr_accessor :party_ranges # damage range for each party member
    attr_accessor :party_labels # label of party move
    attr_accessor :party_battle # indicates we're in battle switch menu
    attr_accessor :party_slot # stores which ally slot is switching (for friend guard calculation)
    attr_accessor :cycle_offset # rotate enemy move 
    attr_accessor :enemy_mega_z # toggle enemy mega z
    attr_accessor :hovering_protect # contains [battler.index, effect (:Protect or :QuickGuard, etc)] or nil if not hovering
  end

  self.preview_range = {}
  self.show_crit = false
  self.incoming_range = {}
  self.incoming_label = {}
  self.enemy_move_idx = {}
  self.key_hold_frames = 0
  self.key_held_reset = false
  self.last_attacker = nil
  self.last_move = nil
  self.target = false
  self.last_target = nil
  self.party_ranges = {}
  self.party_labels = nil
  self.overall_max_idx = 0
  self.party_battle = nil
  self.party_slot = 0
  self.cycle_offset = 0
  self.enemy_mega_z = true
  self.hovering_protect = nil

  # OPTIONS HELPER FUNCTIONS
  # returns true if mod enabled
  def self.enabled? 
    return !($Settings && $Settings.damageCalc == 1) 
  end

  # returns true if only show outgoing
  def self.show_outgoing?
    return enabled? && !($Settings && $Settings.damageCalcSide == 2)
  end
  
  # returns true if only show incoming
  def self.show_incoming?
    return enabled? && !($Settings && $Settings.damageCalcSide == 1)
  end

  # returns true if sync
  def self.synced?
    return enabled? && ($Settings && $Settings.damageCalcSyncIncoming == 1)
  end

  # returns true if hide
  def self.hide?
    return enabled? && ($Settings && $Settings.damageCalcHideIncoming == 1)
  end

  # returns true if show enemy mega z by default
  def self.enemy_mega_z_default?
    return enabled? && !($Settings && $Settings.damageCalcMegaZ == 1)
  end

  # INCOMING DAMAGE HELPER FUNCTIONS
  # use cycle_offset and find move idx for enemy move
  def self.dc_resolveMoveIdx(base_idx, len)
    return nil if InBattleDamageCalc.cycle_offset == 0 && InBattleDamageCalc.hide?
    return InBattleDamageCalc.hide? ? ((base_idx || 0) + InBattleDamageCalc.cycle_offset - 1) % len : ((base_idx || 0) + InBattleDamageCalc.cycle_offset) % len
  end

  # return true if show enemy mega z (for toggle)
  def self.enemy_mega_z?
    return enabled? && InBattleDamageCalc.enemy_mega_z
  end

  # cycle through incoming attack
  def self.dc_cycleEnemyMove(battle, step = 1)
    enemy_moves = DamageCalc.dc_enemyMoves(battle, InBattleDamageCalc.enemy_mega_z?, true)
    return unless !enemy_moves.empty?
    cycle_len = InBattleDamageCalc.hide? ? enemy_moves.length + 1 : enemy_moves.length

    InBattleDamageCalc.cycle_offset = (InBattleDamageCalc.cycle_offset + step) % cycle_len
    dc_updateIncoming(battle)
    dc_updatePartyIncoming(battle, InBattleDamageCalc.overall_max_idx || 0, InBattleDamageCalc.party_slot) if !InBattleDamageCalc.party_battle.nil?
  end

  # find highest damaging move against each ally, updates enemy_move_idx to this index for each ally 
  def self.dc_findHighestIncoming(battle)
    # get all damaging enemy moves
    enemy_moves = DamageCalc.dc_enemyMoves(battle, InBattleDamageCalc.enemy_mega_z?, true)
    return unless !enemy_moves.empty?
    
    overall_max = -1
    InBattleDamageCalc.overall_max_idx = nil
    # calculates damage for each ally, finds index of highest damaging move
    [0, 2].each do |p_idx|
      player = battle.battlers[p_idx]
      next if player.nil? || !player.pokemon || player.isFainted?
      best_max = -1
      enemy_moves.each_with_index do |(opp, move), idx|
        temp_range = DamageCalc.dc_getDamageRanges(move, opp, player)
        max = InBattleDamageCalc.show_crit ? temp_range[5] : temp_range[2]
        if max > best_max
          best_max = max
          InBattleDamageCalc.enemy_move_idx[p_idx] = idx
        end
      end
      if best_max > overall_max
        overall_max = best_max
        InBattleDamageCalc.overall_max_idx = InBattleDamageCalc.enemy_move_idx[p_idx]
      end
    end
    if InBattleDamageCalc.synced? && !overall_max_idx.nil?
      InBattleDamageCalc.enemy_move_idx.keys.each do |i|
        InBattleDamageCalc.enemy_move_idx[i] = InBattleDamageCalc.overall_max_idx 
      end
    end
  end

  # calculate damage for incoming attack according to enemy_move_idx
  def self.dc_updateIncoming(battle)
    InBattleDamageCalc.incoming_label.clear
    InBattleDamageCalc.incoming_range.clear
    return unless InBattleDamageCalc.show_incoming?

    # get all damaging enemy moves
    enemy_moves = DamageCalc.dc_enemyMoves(battle, InBattleDamageCalc.enemy_mega_z?, true)
    return unless !enemy_moves.empty?

    begin
      # if hover protect, add that to effect
      protect_slot, protect_type = InBattleDamageCalc.hovering_protect 
      if !protect_type.nil?
        if protect_type == :Protect 
          if battle.battlers[protect_slot]
            old_protect = battle.battlers[protect_slot].effects[:Protect]
            battle.battlers[protect_slot].effects[:Protect] = :Protect
          end
        else # wide, quick, mat block
          old_protect = battle.sides[0].effects[protect_type]
          battle.sides[0].effects[protect_type] = true
        end
      end
          
      # for each ally, calculate damage
      [0, 2].each do |p_idx|
        player = battle.battlers[p_idx]
        next if player.nil? || !player.pokemon || player.isFainted?
        # find the name of the damaging move and its range
        idx = InBattleDamageCalc.enemy_move_idx[p_idx] 
        if idx.nil? || idx >= enemy_moves.length # start at highest damaging move
          dc_findHighestIncoming(battle)
          idx = InBattleDamageCalc.enemy_move_idx[p_idx] 
        end
        return unless !idx.nil? # in case no damaging move
        idx = dc_resolveMoveIdx(idx, enemy_moves.length)
        next if idx.nil?
        opp, move = enemy_moves[idx]
        InBattleDamageCalc.incoming_range[p_idx] = DamageCalc.dc_getDamageRanges(move, opp, player)
        InBattleDamageCalc.incoming_label[p_idx] = "#{opp.name}: #{move.name}"
        InBattleDamageCalc.incoming_label[p_idx].prepend("(M) ") if opp.isMega?
      end
    ensure
      if !protect_type.nil?
        if protect_type == :Protect 
          if battle.battlers[protect_slot]
            battle.battlers[protect_slot].effects[:Protect] = old_protect
          end
        else
          battle.sides[0].effects[protect_type] = old_protect
        end
      end
    end
  end

  # calculate outgoing damage against enemies in [index] (1 and 3 are opponents) according to battler and move
  def self.dc_updateOutgoing(battle, battler, move, index = [1, 3])
    InBattleDamageCalc.preview_range.clear
    return unless InBattleDamageCalc.show_outgoing? && !battler.nil? && !move.nil?

    # if mega toggled, calc mega damage
    battler = DamageCalc.dc_makeMegaBattler(battle, battler) if battle.megaEvolution[0][battle.pbGetOwnerIndex(battler.index)] == battler.index 

    # for each enemy, calculate damage
    index.each do |i|
      opp = battle.battlers[i]
      if !opp.nil? && opp.pokemon && !opp.isFainted?
        opp = DamageCalc.dc_makeMegaBattler(battle, opp) if InBattleDamageCalc.enemy_mega_z? && (battle.pbCanMegaEvolve?(i)) # factor in enemy mega defense
        InBattleDamageCalc.preview_range[i] = DamageCalc.dc_getDamageRanges(move, battler, opp)
      end
    end
  end

  # PARTY MENU
  # for all non fainted party memebers, update their incoming damage ranges for enemy move at moveid
  def self.dc_updatePartyIncoming(battle, moveid, slot = 0)
    InBattleDamageCalc.party_ranges.clear
    InBattleDamageCalc.party_labels = nil
    return unless InBattleDamageCalc.show_incoming? && !battle.nil? && !moveid.nil?

    # get all damaging enemy moves
    enemy_moves = DamageCalc.dc_enemyMoves(battle, InBattleDamageCalc.enemy_mega_z?, true)
    return unless !enemy_moves.empty? 
    idx = dc_resolveMoveIdx(moveid, enemy_moves.length)
    return unless !idx.nil?

    # get enemy move
    opp, move = enemy_moves[idx]
    InBattleDamageCalc.party_labels = "#{opp.name}: #{move.name}" # label name of enemy move
    InBattleDamageCalc.party_labels.prepend("(M) ") if opp.isMega?

    # get party
    party = battle.pbPartySingleOwner(slot) # from Battle_Scene.rb pbSwitchPlayer

    # for each ally, calculate damage
    party.each_with_index do |pkmn, p_idx|
      next if pkmn.nil? || pkmn.isEgg? || pkmn.hp <= 0
      battler = DamageCalc.dc_makePartyBattler(battle, pkmn, p_idx, slot)
      bench = (battler != battle.battlers[0] && battler != battle.battlers[2])

      # find the name of the damaging move and its range
      begin
        old_battler = battle.battlers[slot]
        battle.battlers[slot] = battler if bench # update party damage preview as if benched pokemon is in correct slot so that current pokemon ability doesn't affect it (friend guard)
        InBattleDamageCalc.party_ranges[pkmn] = DamageCalc.dc_getDamageRanges(move, opp, battler)
      ensure
        battle.battlers[slot] = old_battler
      end
    end
  end

  # DRAW BAR
  # returns the same label and sets size if its too big return label+"..."
  def self.dc_fitText(bitmap, text, max_width, size)
    bitmap.font.size = size
    return text if bitmap.text_size(text).width <= max_width
    trimmed = text.dup
    while trimmed.length > 0 && bitmap.text_size(trimmed + "...").width > max_width
      trimmed = trimmed[0...-1]
    end
    return trimmed.rstrip + "..."
  end
      
  # draw bar and label on battle 
  def self.dc_drawBar(bitmap, battler, hp, bar_x, bar_y, bar_width, bar_height)
    # check good to draw
    return unless InBattleDamageCalc.enabled? && battler && battler.pokemon && hp > 0 && battler.totalhp > 0
    if battler.index.odd? 
      return unless InBattleDamageCalc.show_outgoing?
      range = InBattleDamageCalc.preview_range[battler.index]
    elsif battler.index.even?
      return unless InBattleDamageCalc.show_incoming?
      range = InBattleDamageCalc.incoming_range[battler.index]
    end

    if !range.nil? && range.max > 0 # draw nothing if no damage
      cur_px = [hp * bar_width / battler.totalhp, 2].max.to_grid
      InBattleDamageCalc.dc_fillDamageBars(bitmap, hp, battler.totalhp, range, bar_x, bar_y, bar_width, bar_height, cur_px)
    end

    # draw label of incoming attack
    if battler.index.even?
      label = InBattleDamageCalc.incoming_label[battler.index]
      return unless !label.nil?
      pbSetSmallFont(bitmap)
      y = battler.battle.doublebattle ? 2 : 12
      label = InBattleDamageCalc.dc_fitText(bitmap, label, bar_width, 12) 
      pbDrawTextPositions(bitmap, [[label, bar_x+bar_width, y, true, PBScene::BOXBASE, PBScene::BOXSHADOW]])
    end
  end

  # draw segment
  def self.dc_drawSegment(bitmap, seg_x, seg_w, bar_x, bar_y, bar_width, bar_height, fill_color, border_color)
    return if seg_w <= 0
    border_thickness = bar_height <= 8 ? 1 : 2 # 2 for battle 1 for party
    left = (bar_height > 8 && seg_x == bar_x) ? border_thickness : 0 # left border only when 0% 
    right = (bar_height > 8 && seg_x + seg_w == bar_x + bar_width) ? border_thickness : 0 # right border only when full
    bitmap.fill_rect(seg_x, bar_y, seg_w, bar_height, border_color) # border 
    inner_w = seg_w - left - right
    inner_h = bar_height - 2 * border_thickness
    if inner_w > 0 && inner_h > 0 # in case hp is really small dont draw fill - the hp is represented by border
      bitmap.fill_rect(seg_x+left, bar_y+border_thickness, inner_w, inner_h, fill_color) # inner
    end
  end

  # draw bar, used by drawBar (battle) and fillHPGauge (party)
  def self.dc_fillDamageBars(bitmap, hp, totalhp, range, bar_x, bar_y, bar_width, bar_height, cur_px)
    low_px = ((hp-range[0]) * bar_width / totalhp.to_f).round.clamp(0, cur_px)
    high_px = ((hp-range[2]) * bar_width / totalhp.to_f).round.clamp(0, cur_px)
    crit_low_px = ((hp-range[3]) * bar_width / totalhp.to_f).round.clamp(0, cur_px)
    crit_high_px = ((hp-range[5]) * bar_width / totalhp.to_f).round.clamp(0, cur_px)

    # draw 
    if InBattleDamageCalc.show_crit
      InBattleDamageCalc.dc_drawSegment(bitmap, bar_x+crit_low_px, cur_px-crit_low_px, bar_x, bar_y, bar_width, bar_height, Color.new(110, 114, 126), Color.new(58, 61, 70)) # minimum 
      InBattleDamageCalc.dc_drawSegment(bitmap, bar_x+crit_high_px, crit_low_px-crit_high_px, bar_x, bar_y, bar_width, bar_height, Color.new(235, 56, 68), Color.new(138, 18, 28)) # max crit 
    else
      InBattleDamageCalc.dc_drawSegment(bitmap, bar_x+low_px, cur_px-low_px, bar_x, bar_y, bar_width, bar_height, Color.new(110, 114, 126), Color.new(58, 61, 70)) # minimum 
      InBattleDamageCalc.dc_drawSegment(bitmap, bar_x+high_px, low_px-high_px, bar_x, bar_y, bar_width, bar_height, Color.new(248, 196, 48), Color.new(164, 112, 8)) # max no crit 
    end
  end

  # HOTKEYS
  def self.dc_handleHotkeys(battle)
    changed = nil
    return changed unless InBattleDamageCalc.enabled?
    # toggle
    if Input.triggerex?(:E)
      showing_worst_case = InBattleDamageCalc.hide? ? InBattleDamageCalc.cycle_offset == 1 : InBattleDamageCalc.cycle_offset == 0
      if Input.shiftKeyPressed? # toggle enemy mega z
        InBattleDamageCalc.enemy_mega_z = !InBattleDamageCalc.enemy_mega_z
        InBattleDamageCalc.enemy_mega_z ? pbPlayDecisionSE() : pbPlayCancelSE()
        # need to recalculate all values 
        InBattleDamageCalc.enemy_move_idx.clear if showing_worst_case
        InBattleDamageCalc.dc_updateIncoming(battle)
        InBattleDamageCalc.dc_updatePartyIncoming(battle, InBattleDamageCalc.overall_max_idx || 0, InBattleDamageCalc.party_slot) if !InBattleDamageCalc.party_battle.nil?
        # update outgoing to reflect enemy mega defenses
        if !InBattleDamageCalc.preview_range.empty? && InBattleDamageCalc.last_attacker && InBattleDamageCalc.last_move
          target = InBattleDamageCalc.target ? [InBattleDamageCalc.last_target].select { |t| t && t >= 0 && t.odd? } : [1, 3] # both enemies unless in the middle of targetting 
          InBattleDamageCalc.dc_updateOutgoing(battle, InBattleDamageCalc.last_attacker, InBattleDamageCalc.last_move, target)
        end
        changed = :mega_z
      else # toggle crit
        InBattleDamageCalc.show_crit = !InBattleDamageCalc.show_crit
        pbPlayCursorSE()
        # change worst case in case crit changes it for example if fixed damage move was previous worst case and now another move does more damage
        if showing_worst_case
          InBattleDamageCalc.enemy_move_idx.clear
          InBattleDamageCalc.dc_updateIncoming(battle)
          InBattleDamageCalc.dc_updatePartyIncoming(battle, InBattleDamageCalc.overall_max_idx || 0, InBattleDamageCalc.party_slot) if !InBattleDamageCalc.party_battle.nil?
        end
        changed = :crit
      end
    end

    return changed unless InBattleDamageCalc.show_incoming?
    # rotate enemy move
    if Input.pressex?(:R)
      # reset if key held
      InBattleDamageCalc.key_hold_frames += 1
      if InBattleDamageCalc.key_hold_frames >= 25 && !InBattleDamageCalc.key_held_reset
        InBattleDamageCalc.key_held_reset = true
        InBattleDamageCalc.enemy_move_idx.clear
        InBattleDamageCalc.cycle_offset = 0
        InBattleDamageCalc.dc_updateIncoming(battle)
        InBattleDamageCalc.dc_updatePartyIncoming(battle, InBattleDamageCalc.overall_max_idx || 0, InBattleDamageCalc.party_slot) if !InBattleDamageCalc.party_battle.nil?
        pbPlayCancelSE()
        changed ||= :incoming
      end
    elsif InBattleDamageCalc.key_hold_frames > 0 # rotate
      if !InBattleDamageCalc.key_held_reset
        # rotate backwards if shift+key
        step = Input.shiftKeyPressed? ? -1 : 1
        InBattleDamageCalc.dc_cycleEnemyMove(battle, step)
        pbPlayCursorSE()
        changed ||= :incoming
      end
      InBattleDamageCalc.key_hold_frames = 0
      InBattleDamageCalc.key_held_reset = false
    end
    return changed
  end
end

# OVERRIDES BELOW
# IN BATTLE: GETS DAMAGE RANGE AND ENABLE HOTKEY
class PokeBattle_Scene
  # HELPER FUNCTION
  # refresh each box in index
  def dc_refreshBoxes(idx)
    idx.each do |i|
      box = @sprites["battlebox#{i}"]
      if box && !box.disposed?
        box.refresh
      end
    end
  end

  # clear incoming values
  def dc_clearIncoming
    InBattleDamageCalc.incoming_range.clear
    InBattleDamageCalc.incoming_label.clear
    InBattleDamageCalc.enemy_move_idx.clear
    InBattleDamageCalc.cycle_offset = 0
    InBattleDamageCalc.key_hold_frames = 0
    InBattleDamageCalc.key_held_reset = false
    dc_refreshBoxes([0, 2])
  end

  # INCOMING DAMAGE
  # display incoming damage when command phase 
  alias old_pbBeginCommandPhase pbBeginCommandPhase unless method_defined?(:old_pbBeginCommandPhase)
  def pbBeginCommandPhase
    old_pbBeginCommandPhase
    InBattleDamageCalc.enemy_move_idx.clear
    InBattleDamageCalc.cycle_offset = 0
    InBattleDamageCalc.enemy_mega_z = InBattleDamageCalc.enemy_mega_z_default?
    InBattleDamageCalc.dc_updateIncoming(@battle)
    dc_refreshBoxes([0, 2])
  end

  # INCOMING DAMAGE - TEAM PREVIEW SWITCH SCREEN
  # switch screen
  alias old_pbSwitchPlayer pbSwitchPlayer unless method_defined?(:old_pbSwitchPlayer)
  def pbSwitchPlayer(indices, lax, cancancel)
    begin
      InBattleDamageCalc.party_battle = @battle
      InBattleDamageCalc.party_slot = indices.first || 0 
      # use battle and overall_max_idx to calculate party_ranges and find name of move
      InBattleDamageCalc.dc_updatePartyIncoming(@battle, InBattleDamageCalc.overall_max_idx || 0, InBattleDamageCalc.party_slot)
      return old_pbSwitchPlayer(indices, lax, cancancel)
    ensure
      InBattleDamageCalc.party_battle = nil
      InBattleDamageCalc.party_labels = nil
      InBattleDamageCalc.party_slot = 0
      InBattleDamageCalc.party_ranges.clear
      InBattleDamageCalc.key_hold_frames = 0
      InBattleDamageCalc.key_held_reset = false
      dc_refreshBoxes([0, 1, 2, 3])
    end
  end

  # OUTGOING DAMAGE
  # gets outgoing damage when hovering. ttsMove is called when moving select Move 
  alias old_ttsMove ttsMove unless method_defined?(:old_ttsMove)
  def ttsMove(battler, moveIndex, zmove, interrupt = true)
    old_ttsMove(battler, moveIndex, zmove, interrupt)
    reallyzmove = zmove && battler.pbCompatibleZMoveFromMove?(moveIndex, true)
    move = reallyzmove ? battler.zmoves[moveIndex] : battler.moves[moveIndex]
    return if move.nil?

    # check if hovering protect move
    protect_type = nil
    protect_type = :Protect if [0x0AA, 0x133, 0x140, 0x15C, 0x188, 0x50C, 0x524].include?(move.function)
    protect_type = :WideGuard if move.function == 0x0AC
    protect_type = :QuickGuard if move.function == 0x0AB
    protect_type = :MatBlock if move.function == 0x154 && battler.turncount == 0

    # if hovering protect, updates incoming attack
    new_protect = protect_type ? [battler.index, protect_type] : nil
    if InBattleDamageCalc.hovering_protect != new_protect
      InBattleDamageCalc.hovering_protect = new_protect
      InBattleDamageCalc.dc_updateIncoming(@battle)
      dc_refreshBoxes([0, 2])
    end

    # keep last attacker and move for doubles targetting
    InBattleDamageCalc.last_attacker = battler
    InBattleDamageCalc.last_move = move

    # updates damage range for outgoing attack
    InBattleDamageCalc.dc_updateOutgoing(@battle, battler, move)
    dc_refreshBoxes([1, 3])
  end

  # clear past range for outgoing after changing from menu
  alias old_pbFightMenu pbFightMenu unless method_defined?(:old_pbFightMenu)
  def pbFightMenu(index)
    begin
      return old_pbFightMenu(index)
    ensure
      # updates outgoing 
      InBattleDamageCalc.preview_range.clear
      dc_refreshBoxes([1, 3])

      # updates incoming if user was hovering protect
      if !InBattleDamageCalc.hovering_protect.nil?
        InBattleDamageCalc.hovering_protect = nil
        InBattleDamageCalc.dc_updateIncoming(@battle)
        dc_refreshBoxes([0, 2])
      end
    end
  end

  # OUTGOING DAMAGE - DOUBLES TARGETING
  # sets target to true when selecting a target in doubles
  alias old_pbChooseTarget pbChooseTarget unless method_defined?(:old_pbChooseTarget)
  def pbChooseTarget(index, special: false)
    begin
      InBattleDamageCalc.target = true
      InBattleDamageCalc.last_target = nil
      return old_pbChooseTarget(index, special: special)
    ensure
      InBattleDamageCalc.target = false
      InBattleDamageCalc.last_target = nil
      InBattleDamageCalc.preview_range.clear
      dc_refreshBoxes([1, 3])
    end
  end

  # sets target to true when selecting a target on enemy side in doubles
  alias old_pbChooseTargetOneSide pbChooseTargetOneSide unless method_defined?(:old_pbChooseTargetOneSide)
  def pbChooseTargetOneSide(index, target, special: false)
    begin
      InBattleDamageCalc.target = true
      InBattleDamageCalc.last_target = nil
      return old_pbChooseTargetOneSide(index, target, special: special)
    ensure
      InBattleDamageCalc.target = false
      InBattleDamageCalc.last_target = nil
      InBattleDamageCalc.preview_range.clear
      dc_refreshBoxes([1, 3])
    end
  end

  # update damage preview when hovering enemy in doubles
  alias old_pbUpdateSelected pbUpdateSelected unless method_defined?(:old_pbUpdateSelected)
  def pbUpdateSelected(index)
    old_pbUpdateSelected(index)
    return unless InBattleDamageCalc.target && InBattleDamageCalc.show_outgoing?
    dc_handleHotkeys
    return if index == InBattleDamageCalc.last_target # dont recalculate if hovering same opponent

    InBattleDamageCalc.last_target = index
    target = (index >= 0 && index.odd?) ? [index] : []
    InBattleDamageCalc.dc_updateOutgoing(@battle, InBattleDamageCalc.last_attacker, InBattleDamageCalc.last_move, target)
    dc_refreshBoxes([1, 3])
  end

  # HOTKEYS
  def dc_handleHotkeys
    changed = InBattleDamageCalc.dc_handleHotkeys(@battle)
    dc_refreshBoxes([0, 1, 2, 3]) if changed == :crit || changed == :mega_z
    dc_refreshBoxes([0, 2]) if changed == :incoming
  end

  # enable hot keys during fight window (selecting moves)
  alias old_checkKeyPressesFight checkKeyPressesFight unless method_defined?(:old_checkKeyPressesFight)
  def checkKeyPressesFight
    old_checkKeyPressesFight
    dc_handleHotkeys
  end

  # enable hot keys during command window (selecting command)
  alias old_checkKeyPressesCommand checkKeyPressesCommand unless method_defined?(:old_checkKeyPressesCommand)
  def checkKeyPressesCommand
    old_checkKeyPressesCommand
    dc_handleHotkeys
  end
end

# clear past incoming damage when command phase change
class PokeBattle_Battle
  alias old_pbCommandPhase pbCommandPhase unless method_defined?(:old_pbCommandPhase)
  def pbCommandPhase
    begin
      old_pbCommandPhase
    ensure
      @scene.dc_clearIncoming if (@scene && @scene.respond_to?(:dc_clearIncoming)) # clear incoming damage at end of command phase 
    end
  end

  # toggle megas
  alias old_pbRegisterMegaEvolution pbRegisterMegaEvolution unless method_defined?(:old_pbRegisterMegaEvolution)
  def pbRegisterMegaEvolution(index)
    old_pbRegisterMegaEvolution(index)
    if !pbIsOpposing?(index) && InBattleDamageCalc.last_attacker && InBattleDamageCalc.last_move && InBattleDamageCalc.last_attacker.index == index
      InBattleDamageCalc.dc_updateOutgoing(self, InBattleDamageCalc.last_attacker, InBattleDamageCalc.last_move)
      @scene.dc_refreshBoxes([1, 3]) if @scene && @scene.respond_to?(:dc_refreshBoxes)
    end
  end

  alias old_pbUnRegisterMegaEvolution pbUnRegisterMegaEvolution unless method_defined?(:old_pbUnRegisterMegaEvolution)
  def pbUnRegisterMegaEvolution(index)
    old_pbUnRegisterMegaEvolution(index)
    if !pbIsOpposing?(index) && InBattleDamageCalc.last_attacker && InBattleDamageCalc.last_move && InBattleDamageCalc.last_attacker.index == index
      InBattleDamageCalc.dc_updateOutgoing(self, InBattleDamageCalc.last_attacker, InBattleDamageCalc.last_move)
      @scene.dc_refreshBoxes([1, 3]) if @scene && @scene.respond_to?(:dc_refreshBoxes)
    end
  end
end


# DRAW BARS
# draw normal bar
class PokemonDataBox
  alias old_refresh refresh unless method_defined?(:old_refresh)
  def refresh(loopstop = false)
    old_refresh(loopstop)
    # check if animation done
    return unless InBattleDamageCalc.enabled? && @battler && @battler.pokemon && !@animatingHP

    # get enemy bar coordinates
    bar_width = PBScene::HPGAUGESIZE
    bar_height = @doublebattle ? PBScene::HPGAUGEHEIGHTD : PBScene::HPGAUGEHEIGHTS
    if @battler.index.odd?
      sbX = @doublebattle ? @spritebaseX - 4 : @spritebaseX - 12
      bar_x = sbX + PBScene::HPGAUGE_X + 8
      bar_y = @doublebattle ? PBScene::HPGAUGE_Y - 12 : PBScene::HPGAUGE_Y + 4
    else
      sbX = @doublebattle ? @spritebaseX + 6 : @spritebaseX
      bar_x = sbX + PBScene::HPGAUGE_X 
      bar_y = @doublebattle ? PBScene::HPGAUGE_Y - 12 : PBScene::HPGAUGE_Y 
    end

    # draw
    InBattleDamageCalc.dc_drawBar(self.bitmap, @battler, self.hp, bar_x, bar_y, bar_width, bar_height)

    # redraw status
    if !@battler.status.nil?
      imagepos = []
      if @doublebattle
        imagepos.push([sprintf("Graphics/Pictures/Battle/BattleStatuses" + "D" + "%s", @battler.status), bar_x + 6, bar_y - 2, 0, 0, 64, 28])
      else
        imagepos.push([sprintf("Graphics/Pictures/Battle/BattleStatuses%s", @battler.status), bar_x + 6, bar_y, 0, 0, 64, 28])
      end
      pbDrawImagePositions(self.bitmap, imagepos)
    end
  end
end

# draw boss bar
class BossPokemonDataBox
  alias old_refresh refresh unless method_defined?(:old_refresh)
  def refresh
    old_refresh
    # check if animation done
    return unless InBattleDamageCalc.enabled? && @battler && @battler.pokemon && !@animatingHP

    # get enemy bar coordinates
    bar_x = PBScene::BOSSHPGAUGE_X
    bar_y = @yOffset + PBScene::BOSSHPGAUGE_Y
    bar_width = PBScene::BOSSHPGAUGE 
    bar_height = 12

    # draw
    InBattleDamageCalc.dc_drawBar(self.bitmap, @battler, self.hp, bar_x, bar_y, bar_width, bar_height)

    #redraw shield
    shieldGaugeX = PBScene::SHIELDGAUGE_X
    shieldGaugeY = PBScene::SHIELDGAUGE_Y
    self.bitmap.blt(shieldGaugeX, @yOffset + shieldGaugeY, @shieldsdisplay.bitmap, Rect.new(0, 0, @shieldsdisplay.width, @shieldsdisplay.height))
    shieldX = PBScene::SHIELDS_X # array
    shieldY = PBScene::SHIELDS_Y # array
    if @shieldCount > 0
      count = 0
      loop do
        self.bitmap.blt(shieldGaugeX + shieldX[count], @yOffset + shieldGaugeY + shieldY[count], @shields.bitmap, Rect.new(0, 0, @shields.width, @shields.height))
        count += 1
        break if count == @shieldCount
      end
    end
    battlerTypes = battlerType(battler)
    typepos = []
    typepos.push([sprintf("Graphics/Icons/bosstype%s", battlerTypes[0]), shieldGaugeX + 24, @yOffset + shieldGaugeY + 24, 0, 0, 64, 28])
    if !battler.type2.nil?
      typepos.push([sprintf("Graphics/Icons/bosstype%s", battlerTypes[1]), shieldGaugeX + 44, @yOffset + shieldGaugeY + 24, 0, 0, 64, 28])
    end
    pbDrawImagePositions(self.bitmap, typepos)

    #redraw status
    if @battler.status != nil
      imagepos = []
      doubles = Rejuv ? "D" : ""
      imagepos.push([sprintf("Graphics/Pictures/Battle/BattleStatuses" + doubles + "%s", battler.status), bar_x, bar_y - 2, 0, 0, 64, 28])
      pbDrawImagePositions(self.bitmap, imagepos)
    end
  end
end

# draw SOS bar
class SosPokemonDataBox
  alias old_refresh refresh unless method_defined?(:old_refresh)
  def refresh
    old_refresh
    # check if animation done
    return unless InBattleDamageCalc.enabled? && @battler && @battler.pokemon && !@animatingHP

    # get enemy bar coordinates
    bar_x = PBScene::SOSHPGAUGE_X
    bar_y = PBScene::SOSHPGAUGE_Y
    bar_width = PBScene::SOSHPGAUGE
    bar_height = 12

    # draw
    InBattleDamageCalc.dc_drawBar(self.bitmap, @battler, self.hp, bar_x, bar_y, bar_width, bar_height)

    if !@battler.status.nil?
      imagepos = []
      statusX = Rejuv ? bar_x + 2 : bar_x + 128
      statusY = Rejuv ? bar_y - 2 : bar_y + 2
      doubles = Rejuv ? "D" : ""
      imagepos.push([sprintf("Graphics/Pictures/Battle/BattleStatuses" + doubles + "%s", @battler.status), statusX, statusY, 0, 0, 64, 28])
      pbDrawImagePositions(self.bitmap, imagepos)
    end
  end
end

# PARTY MENU SCREEN
class PokemonScreen_Scene
  # draw enemy move label on party screen
  def dc_drawPartyLabel
    return unless InBattleDamageCalc.party_battle && InBattleDamageCalc.show_incoming?
    if @sprites["dc_label"].nil? || @sprites["dc_label"].disposed?
      @sprites["dc_label"] = BitmapSprite.new(Graphics.width, Graphics.height, @viewport)
      @sprites["dc_label"].z = 10
    end
    bitmap = @sprites["dc_label"].bitmap
    bitmap.clear
    return unless !InBattleDamageCalc.party_labels.nil?
    text = InBattleDamageCalc.party_labels
    pbSetSmallFont(bitmap)
    text = InBattleDamageCalc.dc_fitText(bitmap, text, 280, 25)
    pbDrawTextPositions(bitmap, [[text, 12, 296, false, Color.new(248, 248, 248), Color.new(40, 40, 40)]])
  end

  alias old_pbRefresh pbRefresh unless method_defined?(:old_pbRefresh)
  def pbRefresh
    old_pbRefresh
    dc_drawPartyLabel
  end

  alias old_update update unless method_defined?(:old_update)
  def update
    old_update
    return unless InBattleDamageCalc.party_battle && InBattleDamageCalc.enabled?
    changed = InBattleDamageCalc.dc_handleHotkeys(InBattleDamageCalc.party_battle)
    pbRefresh if !changed.nil?
  end
end

# draw party hp
class PokeSelectionSprite
  alias old_fillHPGauge fillHPGauge unless method_defined?(:old_fillHPGauge)
  def fillHPGauge(hpgauge, hpzone)
    old_fillHPGauge(hpgauge, hpzone)
    return unless InBattleDamageCalc.party_battle && InBattleDamageCalc.show_incoming? && @pokemon && @pokemon.hp > 0 && @pokemon.totalhp > 0
    range = InBattleDamageCalc.party_ranges[@pokemon] 
    return if range.nil? || range.max <= 0

    # get party hp coordinates
    bar_x = @gaugeX
    bar_y = @gaugeY
    bar_width = 96
    bar_height = 8
    cur_px = hpgauge
    InBattleDamageCalc.dc_fillDamageBars(self.bitmap, @pokemon.hp, @pokemon.totalhp, range, bar_x, bar_y, bar_width, bar_height, cur_px)
  end
end

# MENU OPTION
# menu
class PokemonOptions
  attr_accessor :damageCalc # 0 -> on, 1 -> off
  attr_accessor :damageCalcSide # 0 -> both, 1 -> only our attacks, 2 -> only enemy attack
  attr_accessor :damageCalcSyncIncoming # 0 -> In doubles, show strongest incoming attack separately, 1 -> In doubles shows the same incoming attack against both pokemon
  attr_accessor :damageCalcHideIncoming # 0 -> In doubles, starts showing incoming as max damage, 1 -> Starts not showing incoming
  attr_accessor :damageCalcMegaZ # 0 -> If enemy can mega/z, calculates assuming they do, 1 -> assumes enemy does not mega/z 

  # initialize default
  alias old_fixMissingValues fixMissingValues unless method_defined?(:old_fixMissingValues)
  def fixMissingValues
    old_fixMissingValues
    @damageCalc = 0 if @damageCalc.nil? # on by default
    @damageCalcSide = 0 if @damageCalcSide.nil? # both by default
    @damageCalcSyncIncoming = 0 if @damageCalcSyncIncoming.nil? # Separate by default
    @damageCalcHideIncoming = 0 if @damageCalcHideIncoming.nil? # Show by default
    @damageCalcMegaZ = 0 if @damageCalcMegaZ.nil? # on by default 
  end
end

# display options
class PokemonOptionScene
  alias old_initOptions initOptions unless method_defined?(:old_initOptions)
  def initOptions
    ret = old_initOptions
    idx = ret.index{ |f| !f.is_a?(String) && f.name == _INTL("Max Battle Logs")} # find last item in battle section of option
    return ret unless !idx.nil?
    ret.insert(
      idx + 1, 
      EnumOption.new(
        _INTL("Damage Calculator"), [_INTL("On"), _INTL("Off")],
        proc { $Settings.damageCalc },
        proc { |value| $Settings.damageCalc = value },
        _INTL("Choose whether to enable damage calculator mod.")
      )
    )
    ret.insert(
      idx + 2, 
      EnumOption.new(
        _INTL("Damage Preview"), [_INTL("Both"), _INTL("Out"), _INTL("In")],
        proc { $Settings.damageCalcSide },
        proc { |value| $Settings.damageCalcSide = value },
        _INTL("Choose whether to display only incoming or outgoing attacks.")
      )
    )
    ret.insert(
      idx + 3, 
      EnumOption.new(
        _INTL("Sync Incoming"), [_INTL("Separate"), _INTL("Synced")],
        proc { $Settings.damageCalcSyncIncoming },
        proc { |value| $Settings.damageCalcSyncIncoming = value },
        _INTL("In doubles, synced sets default enemy attack to be the same for both allies.")
      )
    )
    ret.insert(
      idx + 4, 
      EnumOption.new(
        _INTL("Incoming Default"), [_INTL("Show"), _INTL("Hide")],
        proc { $Settings.damageCalcHideIncoming },
        proc { |value| $Settings.damageCalcHideIncoming = value },
        _INTL("Choose to hide incoming damage at battle start. Press R to show.")
      )
    )
    ret.insert(
      idx + 5, 
      EnumOption.new(
        _INTL("Enemy Mega/Z"), [_INTL("On"), _INTL("Off")],
        proc { $Settings.damageCalcMegaZ },
        proc { |value| $Settings.damageCalcMegaZ = value },
        _INTL("Damage preview assumes enemy always Mega/Z's. Turn off to avoid spoiling enemy items.")
      )
    )
    return ret
  end
end

