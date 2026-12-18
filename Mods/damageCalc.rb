# todo: dynamic base power moves (present, magnitude)
#       multihit
module DamageCalc
  class << self
    attr_accessor :active
    attr_accessor :force_crit
    attr_accessor :last_range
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
    attr_accessor :cycle_offset # rotate enemy move 
  end

  # OPTIONS FUNCTIONS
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

  # INCOMING HELPER FUNCTIONS
  # create opponent and moves array for incoming attacks
  def self.dc_enemyMoves(battle)
    list = []
    return list unless !battle.nil?
    [1, 3].each do |i|
      opp = battle.battlers[i]
      next if opp.nil? || !opp.pokemon || opp.isFainted?
      opp.moves.each do |m|
        next if m.nil? || m.pbIsStatus?
        list.push([opp, m])
      end
    end
    return list
  end

  def self.dc_resolveMoveIdx(base_idx, len)
    return nil if DamageCalc.cycle_offset == 0 && DamageCalc.hide?
    return DamageCalc.hide? ? ((base_idx || 0) + DamageCalc.cycle_offset - 1) % len : ((base_idx || 0) + DamageCalc.cycle_offset) % len
  end

  # find highest damaging move against each ally, updates enemy_move_idx to this index for each ally 
  def self.dc_findHighestIncoming(battle)
    # get all damaging enemy moves
    enemy_moves = dc_enemyMoves(battle)
    return unless !enemy_moves.empty?
    
    overall_max = -1
    DamageCalc.overall_max_idx = nil
    # calculates damage for each ally, finds index of highest damaging move
    [0, 2].each do |p_idx|
      player = battle.battlers[p_idx]
      next if player.nil? || !player.pokemon || player.isFainted?
      best_max = -1
      enemy_moves.each_with_index do |(opp, move), idx|
        temp_range = DamageCalc.dc_getDamageRanges(move, opp, player)
        max = DamageCalc.show_crit ? temp_range[5] : temp_range[2]
        if max > best_max
          best_max = max
          DamageCalc.enemy_move_idx[p_idx] = idx
        end
      end
      if best_max > overall_max
        overall_max = best_max
        DamageCalc.overall_max_idx = DamageCalc.enemy_move_idx[p_idx]
      end
    end
    if DamageCalc.synced? && !overall_max_idx.nil?
      DamageCalc.enemy_move_idx.keys.each do |i|
        DamageCalc.enemy_move_idx[i] = DamageCalc.overall_max_idx 
      end
    end
  end

  # calculate damage for incoming attack according to enemy_move_idx
  def self.dc_updateIncoming(battle)
    DamageCalc.incoming_label.clear
    DamageCalc.incoming_range.clear
    return unless DamageCalc.show_incoming?

    # get all damaging enemy moves
    enemy_moves = dc_enemyMoves(battle)
    return unless !enemy_moves.empty?

    # for each ally, calculate damage
    [0, 2].each do |p_idx|
      player = battle.battlers[p_idx]
      next if player.nil? || !player.pokemon || player.isFainted?
      # find the name of the damaging move and its range
      idx = DamageCalc.enemy_move_idx[p_idx] 
      if idx.nil? || idx >= enemy_moves.length # start at highest damaging move
        dc_findHighestIncoming(battle)
        idx = DamageCalc.enemy_move_idx[p_idx] 
      end
      return unless !idx.nil? # in case no damaging move
      idx = dc_resolveMoveIdx(idx, enemy_moves.length)
      next if idx.nil?
      opp, move = enemy_moves[idx]
      DamageCalc.incoming_range[p_idx] = DamageCalc.dc_getDamageRanges(move, opp, player)
      DamageCalc.incoming_label[p_idx] = "#{opp.name}: #{move.name}"
    end
  end

  # cycle through incoming attack
  def self.dc_cycleEnemyMove(battle, step = 1)
    enemy_moves = DamageCalc.dc_enemyMoves(battle)
    return unless !enemy_moves.empty?
    cycle_len = DamageCalc.hide? ? enemy_moves.length + 1 : enemy_moves.length

    DamageCalc.cycle_offset = (DamageCalc.cycle_offset + step) % cycle_len
    dc_updateIncoming(battle)
    dc_updatePartyIncoming(battle, DamageCalc.overall_max_idx || 0, 0) if !DamageCalc.party_battle.nil?
  end

  # PARTY MENU 
  # turn inactive party member into battler so calc works returns battler
  def self.dc_makePartyBattler(battle, pkmn, party_idx, slot = 0)
    # dont update active party members
    [0, 2].each do |i|
      b = battle.battlers[i]
      return b if b && b.pokemon == pkmn
    end
    # for non active members
    pkmn_tmp = pkmn.clone
    fb = PokeBattle_Battler.new(battle, slot, true)
    fb.pbInitPokemon(pkmn_tmp, party_idx)
    fb.pbInitEffects(batonpass: false, fakebattler: true) # doesn't account for stat boosts upon switching in
    fb.originalpokemon = pkmn # for accessing permanent effects from Battle_AI.rb
    return fb
  end

  # update party ranges for all non fainted party members and party labels for the current move
  def self.dc_updatePartyIncoming(battle, moveid, slot = 0)
    DamageCalc.party_ranges.clear
    DamageCalc.party_labels = nil
    return unless DamageCalc.show_incoming? && !battle.nil? && !moveid.nil?

    # get all damaging enemy moves
    enemy_moves = dc_enemyMoves(battle)
    return unless !enemy_moves.empty? 
    idx = dc_resolveMoveIdx(moveid, enemy_moves.length)
    return unless !idx.nil?

    # get enemy move
    opp, move = enemy_moves[idx]
    DamageCalc.party_labels = "#{opp.name}: #{move.name}" # label name of enemy move

    # get party
    party = battle.pbPartySingleOwner(slot) # from Battle_Scene.rb pbSwitchPlayer

    # for each ally, calculate damage
    party.each_with_index do |pkmn, p_idx|
      next if pkmn.nil? || pkmn.isEgg? || pkmn.hp <= 0
      battler = dc_makePartyBattler(battle, pkmn, p_idx, slot)

      # find the name of the damaging move and its range
      DamageCalc.party_ranges[pkmn] = DamageCalc.dc_getDamageRanges(move, opp, battler)
    end
  end

  # gets 6 values: [low, no_roll, high, low_crit, no_roll_crit, high_crit]
  def self.dc_getDamageRanges(move, attacker, opponent)
    if move.nil? || opponent.nil? || opponent.isFainted? || move.pbIsStatus?
      return [0, 0, 0, 0, 0, 0]
    else
      old_preemptive = move.preEmptiveCalc
      # for moldbreaker
      old_moldbroken = opponent.moldbroken
      # for spectral thief
      old_att_stages = nil
      old_opp_stages = nil
      # for moves that change type or category (Tera Starstorm, etc)
      old_type = move.type
      old_category = move.category
      # for moves with dynamic base power (magnitude, etc)
      old_calcbasedmg = move.calcbasedmg
      # for multihit
      old_parental = attacker.effects[:ParentalBond]
      old_typh = attacker.effects[:TyphBond]
      old_cinc = attacker.effects[:CincCrest]
      old_participants = move.participants
      # protean libero
      old_type1 = attacker.type1
      old_type2 = attacker.type2
      begin
        move.preEmptiveCalc = true
        # edge cases
        # activate moldbreaker
        opponent.moldbroken = ([:MOLDBREAKER, :TERAVOLT, :TURBOBLAZE].include?(attacker.ability) || [0x166, 0x176, 0x200].include?(move.function)) && 
          !opponent.hasWorkingItem(:ABILITYSHIELD)

        # update moves that change type
        if move.function == 0x20E # mirror beam
          move.type = move.smartDamageType(attacker, opponent, attacker.effects[:ReflectorTypes] + [$cache.moves[move.move].type])        
        elsif move.function == 0x206 # probopass crest
          move.type = move.smartDamageType(attacker, opponent, [:STEEL, :ROCK, :ELECTRIC])
        end

        # update moves that change category
        if [0x176, 0x20D, 0x309, 0x80A, 0x80B, 0x81E, 0x82A].include?(move.function) || # Photon Geyser, etc
            (move.function == 0x522 && attacker.isStellarTerapagos?) || # Tera Starstorm
            (move.function == 0x9F && (attacker.crested == :SILVALLY || # Multi attack
            move.battle.FE == :DEUXFINALIS))
          movetarget = ([0x176, 0x522, 0x82A].include?(move.function) || move.function == 0x9F && move.battle.FE != :DEUXFINALIS) ? nil : opponent
          moldBrokenArray = [0, 1, 2, 3].map{|idx| move.battle.battlers[idx].moldbroken}
          move.category = move.smartDamageCategory(attacker, movetarget, moldBrokenArray: moldBrokenArray)
        end

        # check immunities
        hitflags = [:Success]
        move.pbTypeImmunities(attacker, [opponent], hitflags)
        if (hitflags.first != :Success || 
            move.bulletMove? && (opponent.ability == :BULLETPROOF && !opponent.moldbroken) || 
            (move.battle.pbWeather(attacker) == :SUNNYDAY && move.battle.state.effects[:HarshSunlight] && move.pbType(attacker) == :WATER) ||
            (move.battle.pbWeather(attacker) == :RAINDANCE && move.battle.state.effects[:HeavyRain] && move.pbType(attacker) == :FIRE))
          return [0, 0, 0, 0, 0, 0]
        end
        
        # psywave
        if move.function == 0x06F
          low = (attacker.level * (move.battle.FE == :DEEPEARTH ? 1.0 : 0.5)).floor
          high = (attacker.level * (move.battle.FE == :DEEPEARTH ? 2.0 : 1.5)).floor
          mid = ((low + high) / 2.0).floor
          dmg_array = []
          dmg = move.applyTradePowerForAcc(low, attacker, opponent)
          dmg_array[0] = dmg_array[3] = dmg
          dmg = move.applyTradePowerForAcc(mid, attacker, opponent)
          dmg_array[1] = dmg_array[4] = dmg
          dmg = move.applyTradePowerForAcc(high, attacker, opponent)
          dmg_array[2] = dmg_array[5] = dmg
          return dmg_array
        end

        # TODO variable base power
        if move.function == 0x094 || move.function == 0x095
          move.calcbasedmg = 80
        end

        # TODO multihit 
        min_hits = attacker.pbGetHitNumber(move, norandomness: true)
        if [0x0C0, 0x307].include?(move.function) || attacker.effects[:CincCrest]
          max_hits = 5
        elsif move.function == 0x50A
          max_hits = 10
        else
          max_hits = min_hits
        end

        # crit rate for guaranteed crit/no crit
        crit_rate = move.pbCritRate?(attacker, opponent)

        # protean libero
        type = move.pbType(attacker)
        protean = ([:PROTEAN, :LIBERO].include?(attacker.ability) && (Gen < 9 || !attacker.effects[:ProteanUsed])) ||
          (attacker.crested == :GOTHITELLE && [:PSYCHIC, :DARK].include?(type)) ||
        (attacker.crested == :REUNICLUS && ((move.pbIsPhysical?(attacker) && type == :FIGHTING) || (move.pbIsSpecial?(attacker) && type == :PSYCHIC)))
        if protean
          attacker.type1 = move.pbType(attacker)
          attacker.type2 = nil
        end

        # spectral thief
        if move.function == 0x16E
          old_att_stages = attacker.stages.dup
          old_opp_stages = opponent.stages.dup
          for i in PBStats::All
            if opponent.stages[i] > 0
              oppboost = opponent.stages[i]
              oppboost *= 2 if attacker.ability == :SIMPLE
              oppboost *= -1 if attacker.ability == :CONTRARY
              attacker.stages[i] += oppboost
              attacker.stages[i] = attacker.stages[i].clamp(-6, 6)
              opponent.stages[i] = 0
            end
          end         
        end

        DamageCalc.active = true
        DamageCalc.last_range = nil
        if crit_rate < 3 # if >= 3, guaranteed crit so skip this
          # no_crit
          DamageCalc.force_crit = false
          if move.function == 0x16E # spectral thief
            dmg_range = PokeBattle_Move.instance_method(:pbCalcDamage).bind(move).call(attacker, opponent)
          else # other
            dmg_range = move.pbCalcDamage(attacker, opponent)
          end
          # if pbCalcDamage doesn't use pbCalcTotalDamage, (eg. immune) then last_range is still nil so want to take dmg_range
          no_crit = DamageCalc.last_range || [dmg_range, dmg_range, dmg_range]  
        end

        DamageCalc.last_range = nil
        if crit_rate >= 0 # if < 0 can't crit, skip
          # crit
          DamageCalc.force_crit = true
          if move.function == 0x16E
            dmg_range = PokeBattle_Move.instance_method(:pbCalcDamage).bind(move).call(attacker, opponent)
          else # other
            dmg_range = move.pbCalcDamage(attacker, opponent)
          end
          crit = DamageCalc.last_range || [dmg_range, dmg_range, dmg_range]
        end

        # guaranteed crit/no crit
        if crit_rate >= 3
          no_crit = crit
        elsif crit_rate < 0
          crit = no_crit
        end

        # change rolls (no roll or concert)
        if move.battle.FE == :CONCERT1 # concert 1, min roll
          no_crit = [no_crit[0]]*3
          crit = [crit[0]]*3
        elsif move.battle.FE == :CONCERT4 # concert 4, max roll
          no_crit = [no_crit[2]]*3
          crit = [crit[2]]*3
        elsif $game_switches[:No_Damage_Rolls] && !move.battle.isOnline? # no roll active
          no_crit = [no_crit[1]]*3
          crit = [crit[1]]*3
        end
        return no_crit+crit
      ensure
        # restore state
        DamageCalc.active = false
        DamageCalc.force_crit = nil
        DamageCalc.last_range = nil
        move.preEmptiveCalc = old_preemptive
        opponent.moldbroken = old_moldbroken
        if !old_att_stages.nil? && !old_opp_stages.nil?
          attacker.stages.replace(old_att_stages)
          opponent.stages.replace(old_opp_stages)
        end
        move.type = old_type
        move.category = old_category
        move.calcbasedmg = old_calcbasedmg
        attacker.effects[:ParentalBond] = old_parental
        attacker.effects[:TyphBond] = old_typh
        attacker.effects[:CincCrest] = old_cinc
        move.participants = old_participants
        attacker.type1 = old_type1
        attacker.type2 = old_type2
      end
    end
  end

  # draw bar 
  def self.dc_drawBar(bitmap, battler, hp, bar_x, bar_y, bar_width, bar_height)
    # check good to draw
    return unless DamageCalc.enabled? && battler && battler.pokemon && hp > 0 && battler.totalhp > 0
    if battler.index.odd? 
      return unless DamageCalc.show_outgoing?
      range = DamageCalc.preview_range[battler.index]
    elsif battler.index.even?
      return unless DamageCalc.show_incoming?
      range = DamageCalc.incoming_range[battler.index]
    end

    if !range.nil? && range.max > 0 # draw nothing if no damage
      cur_px = [hp * bar_width / battler.totalhp, 2].max.to_grid
      DamageCalc.dc_fillDamageBars(bitmap, hp, battler.totalhp, range, bar_x, bar_y, bar_width, bar_height, cur_px)
    end

    # draw label incoming attack
    if battler.index.even?
      label = DamageCalc.incoming_label[battler.index]
      return unless !label.nil?
      pbSetSmallFont(bitmap)
      if !battler.battle.doublebattle
        bitmap.font.size = 16
        pbDrawTextPositions(bitmap, [[label, bar_x+4, 78, false, PBScene::BOXBASE, PBScene::BOXSHADOW]])
      else
        bitmap.font.size = 12
        pbDrawTextPositions(bitmap, [[label, bar_x+bar_width, 2, true, PBScene::BOXBASE, PBScene::BOXSHADOW]])
      end
    end
  end

  def self.dc_fillDamageBars(bitmap, hp, totalhp, range, bar_x, bar_y, bar_width, bar_height, cur_px)
    low_px = ((hp-range[0]) * bar_width / totalhp.to_f).round.clamp(0, cur_px)
    high_px = ((hp-range[2]) * bar_width / totalhp.to_f).round.clamp(0, cur_px)
    crit_low_px = ((hp-range[3]) * bar_width / totalhp.to_f).round.clamp(0, cur_px)
    crit_high_px = ((hp-range[5]) * bar_width / totalhp.to_f).round.clamp(0, cur_px)

    # draw 
    if DamageCalc.show_crit
      bitmap.fill_rect(bar_x+crit_low_px, bar_y, cur_px-crit_low_px, bar_height, Color.new(211, 211, 211, 175)) # mimimum damage crit
      bitmap.fill_rect(bar_x+crit_high_px, bar_y, crit_low_px-crit_high_px, bar_height, Color.new(255, 0, 0, 120)) # max range crit
    else
      bitmap.fill_rect(bar_x+low_px, bar_y, cur_px-low_px, bar_height, Color.new(211, 211, 211, 175)) # minimum damage no crit
      bitmap.fill_rect(bar_x+high_px, bar_y, low_px-high_px, bar_height, Color.new(255, 210, 40, 200)) # max range no crit
    end
  end

  # HOTKEYS
  def self.dc_handleHotkeys(battle)
    changed = nil
    return changed unless DamageCalc.enabled?
    # show crit
    if Input.triggerex?(:E)
      DamageCalc.show_crit = !DamageCalc.show_crit
      pbPlayCursorSE()
      DamageCalc.dc_updateIncoming(battle) # in case crit changes worst case move eg. if fixed damage move was worst case before
      changed = :crit
    end

    return changed unless DamageCalc.show_incoming?
    # rotate enemy move
    if Input.pressex?(:R)
      # reset if key held
      DamageCalc.key_hold_frames += 1
      if DamageCalc.key_hold_frames >= 25 && !DamageCalc.key_held_reset
        DamageCalc.key_held_reset = true
        DamageCalc.enemy_move_idx.clear
        DamageCalc.cycle_offset = 0
        DamageCalc.dc_updateIncoming(battle)
        DamageCalc.dc_updatePartyIncoming(battle, DamageCalc.overall_max_idx || 0) if !DamageCalc.party_battle.nil?
        pbPlayCancelSE()
        changed ||= :incoming
      end
    elsif DamageCalc.key_hold_frames > 0 # rotate
      if !DamageCalc.key_held_reset
        # rotate backwards if shift+key
        step = Input.shiftKeyPressed? ? -1 : 1
        DamageCalc.dc_cycleEnemyMove(battle, step)
        pbPlayCursorSE()
        puts DamageCalc.incoming_label.inspect
        changed ||= :incoming
      end
      DamageCalc.key_hold_frames = 0
      DamageCalc.key_held_reset = false
    end
    return changed
  end

  self.active = false
  self.force_crit = nil
  self.last_range = nil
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
  self.cycle_offset = 0
end

# updates DamageState if force_crit is active
class PokeBattle_DamageState
  alias old_dc_critical critical unless method_defined?(:old_dc_critical)
  def critical
    if !DamageCalc.force_crit.nil?
      return DamageCalc.force_crit
    else
      return old_dc_critical
    end
  end
end

# expose variables needed for damage calc
class PokeBattle_Move
  attr_accessor :preEmptiveCalc
  attr_accessor :calcbasedmg
  attr_accessor :participants
end

# sets up pbCalcTotalDamge to calculate range when DamageCalc.active is true
alias old_calcTotalDamage pbCalcTotalDamage unless defined?(old_calcTotalDamage)
def pbCalcTotalDamage(
  damage, spread, bond, weather, glaive, crit, random,
  stab, type, burn, final, protect, opponent
)
  if !DamageCalc.active || !DamageCalc.enabled?
    return old_calcTotalDamage(
      damage, spread, bond, weather, glaive, crit, random, 
      stab, type, burn, final, protect, opponent
    )
  else
    crit_mult = DamageCalc.force_crit ? 1.5 : 1.0
    low = old_calcTotalDamage(
      damage, spread, bond, weather, glaive, crit_mult, 0.85, 
      stab, type, burn, final, protect, opponent
    )
    no_roll = old_calcTotalDamage(
      damage, spread, bond, weather, glaive, crit_mult, 0.93, 
      stab, type, burn, final, protect, opponent
    )
    high = old_calcTotalDamage(
      damage, spread, bond, weather, glaive, crit_mult, 1.0, 
      stab, type, burn, final, protect, opponent
    )
    DamageCalc.last_range = [low, no_roll, high]
    return low
  end
end

# get damage range during battle and handles hotkeys
class PokeBattle_Scene
  # HELPER FUNCTIONS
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
    DamageCalc.incoming_range.clear
    DamageCalc.incoming_label.clear
    DamageCalc.enemy_move_idx.clear
    DamageCalc.cycle_offset = 0
    DamageCalc.key_hold_frames = 0
    DamageCalc.key_held_reset = false
    dc_refreshBoxes([0, 2])
  end

  # INCOMING DAMAGE
  # display incoming damage when command phase 
  alias old_pbBeginCommandPhase pbBeginCommandPhase unless method_defined?(:old_pbBeginCommandPhase)
  def pbBeginCommandPhase
    old_pbBeginCommandPhase
    DamageCalc.enemy_move_idx.clear
    DamageCalc.cycle_offset = 0
    DamageCalc.dc_updateIncoming(@battle)
    dc_refreshBoxes([0, 2])
  end

  # INCOMING DAMAGE - TEAM PREVIEW SWITCH SCREEN
  # switch screen
  alias old_pbSwitchPlayer pbSwitchPlayer unless method_defined?(:old_pbSwitchPlayer)
  def pbSwitchPlayer(indices, lax, cancancel)
    begin
      DamageCalc.party_battle = @battle
      # use battle and overall_max_idx to calculate party_ranges and find name of move
      DamageCalc.dc_updatePartyIncoming(@battle, DamageCalc.overall_max_idx || 0)
      return old_pbSwitchPlayer(indices, lax, cancancel)
    ensure
      DamageCalc.party_battle = nil
      DamageCalc.party_labels = nil
      DamageCalc.party_ranges.clear
      DamageCalc.key_hold_frames = 0
      DamageCalc.key_held_reset = false
      dc_refreshBoxes([0, 1, 2, 3])
    end
  end

  # OUTGOING DAMAGE
  # gets outgoing damage when hovering
  alias old_ttsMove ttsMove unless method_defined?(:old_ttsMove)
  def ttsMove(battler, moveIndex, zmove, interrupt = true)
    old_ttsMove(battler, moveIndex, zmove, interrupt)
    DamageCalc.preview_range.clear
    return unless DamageCalc.show_outgoing?
    reallyzmove = zmove && battler.pbCompatibleZMoveFromMove?(moveIndex, true)
    move = reallyzmove ? battler.zmoves[moveIndex] : battler.moves[moveIndex]
    DamageCalc.last_attacker = battler
    DamageCalc.last_move = move

    # for each enemy, calculate damage
    [1, 3].each do |i|
      opp = @battle.battlers[i]
      if !(opp.nil? || !opp.pokemon || opp.isFainted?)
        DamageCalc.preview_range[i] = DamageCalc.dc_getDamageRanges(move, battler, opp)
      end
    end
    dc_refreshBoxes([1, 3])
    puts DamageCalc.preview_range.inspect
  end

  # clear past range for outgoing after changing from menu
  alias old_pbFightMenu pbFightMenu unless method_defined?(:old_pbFightMenu)
  def pbFightMenu(index)
    begin
      return old_pbFightMenu(index)
    ensure
      DamageCalc.preview_range.clear
      dc_refreshBoxes([1, 3])
    end
  end

  # OUTGOING DAMAGE - DOUBLES TARGETING
  # sets target to true when selecting a target in doubles
  alias old_pbChooseTarget pbChooseTarget unless method_defined?(:old_pbChooseTarget)
  def pbChooseTarget(index, special: false)
    begin
      DamageCalc.target = true
      DamageCalc.last_target = nil
      return old_pbChooseTarget(index, special: special)
    ensure
      DamageCalc.target = false
      DamageCalc.last_target = nil
      DamageCalc.preview_range.clear
      dc_refreshBoxes([1, 3])
    end
  end

  # sets target to true when selecting a target on enemy side in doubles
  alias old_pbChooseTargetOneSide pbChooseTargetOneSide unless method_defined?(:old_pbChooseTargetOneSide)
  def pbChooseTargetOneSide(index, target, special: false)
    begin
      DamageCalc.target = true
      DamageCalc.last_target = nil
      return old_pbChooseTargetOneSide(index, target, special: special)
    ensure
      DamageCalc.target = false
      DamageCalc.last_target = nil
      DamageCalc.preview_range.clear
      dc_refreshBoxes([1, 3])
    end
  end

  # update damage preview when hovering enemy in doubles
  alias old_pbUpdateSelected pbUpdateSelected unless method_defined?(:old_pbUpdateSelected)
  def pbUpdateSelected(index)
    old_pbUpdateSelected(index)
    return unless DamageCalc.target && DamageCalc.show_outgoing?
    dc_handleHotkeys
    return if index == DamageCalc.last_target # dont recalculate if hovering same opponent

    DamageCalc.last_target = index
    DamageCalc.preview_range.clear
    if index >= 0 && index.odd?
      opp = @battle.battlers[index]
      if !opp.nil? && opp.pokemon && !opp.isFainted?
        DamageCalc.preview_range[index] = DamageCalc.dc_getDamageRanges(DamageCalc.last_move, DamageCalc.last_attacker, opp)
      end
    end
    dc_refreshBoxes([1, 3])
  end

  # hotkeys
  def dc_handleHotkeys
    changed = DamageCalc.dc_handleHotkeys(@battle)
    dc_refreshBoxes([0, 1, 2, 3]) if changed == :crit
    dc_refreshBoxes([0, 2]) if changed == :incoming
  end

  # handle hot keys during fight window
  alias old_checkKeyPressesFight checkKeyPressesFight unless method_defined?(:old_checkKeyPressesFight)
  def checkKeyPressesFight
    old_checkKeyPressesFight
    dc_handleHotkeys
  end

  # handle hot keys during command window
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
end

# DRAW BARS
# draw normal bar
class PokemonDataBox
  alias old_refresh refresh unless method_defined?(:old_refresh)
  def refresh(loopstop = false)
    old_refresh(loopstop)
    # check if animation done
    return unless DamageCalc.enabled? && @battler && @battler.pokemon && !@animatingHP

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
    DamageCalc.dc_drawBar(self.bitmap, @battler, self.hp, bar_x, bar_y, bar_width, bar_height)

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
    return unless DamageCalc.enabled? && @battler && @battler.pokemon && !@animatingHP

    # get enemy bar coordinates
    bar_x = PBScene::BOSSHPGAUGE_X
    bar_y = @yOffset + PBScene::BOSSHPGAUGE_Y
    bar_width = PBScene::BOSSHPGAUGE 
    bar_height = 12

    # draw
    DamageCalc.dc_drawBar(self.bitmap, @battler, self.hp, bar_x, bar_y, bar_width, bar_height)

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
    return unless DamageCalc.enabled? && @battler && @battler.pokemon && !@animatingHP

    # get enemy bar coordinates
    bar_x = PBScene::SOSHPGAUGE_X
    bar_y = PBScene::SOSHPGAUGE_Y
    bar_width = PBScene::SOSHPGAUGE
    bar_height = 12

    # draw
    DamageCalc.dc_drawBar(self.bitmap, @battler, self.hp, bar_x, bar_y, bar_width, bar_height)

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

# draw party hp
class PokeSelectionSprite
  alias old_fillHPGauge fillHPGauge unless method_defined?(:old_fillHPGauge)
  def fillHPGauge(hpgauge, hpzone)
    old_fillHPGauge(hpgauge, hpzone)
    return unless DamageCalc.party_battle && DamageCalc.show_incoming? && @pokemon && @pokemon.hp > 0 && @pokemon.totalhp > 0
    range = DamageCalc.party_ranges[@pokemon] 
    return if range.nil? || range.max <= 0

    # get party hp coordinates
    bar_x = @gaugeX
    bar_y = @gaugeY
    bar_width = 96
    bar_height = 8
    cur_px = hpgauge
    DamageCalc.dc_fillDamageBars(self.bitmap, @pokemon.hp, @pokemon.totalhp, range, bar_x, bar_y, bar_width, bar_height, cur_px)
  end
end

# PARTY MENU SCREEN
class PokemonScreen_Scene
  # draw enemy move label on party screen
  def dc_drawPartyLabel
    return unless DamageCalc.party_battle && DamageCalc.show_incoming?
    if @sprites["dc_label"].nil? || @sprites["dc_label"].disposed?
      @sprites["dc_label"] = BitmapSprite.new(Graphics.width, Graphics.height, @viewport)
      @sprites["dc_label"].z = 10
    end
    bitmap = @sprites["dc_label"].bitmap
    bitmap.clear
    return unless !DamageCalc.party_labels.nil?
    text = DamageCalc.party_labels
    pbSetSmallFont(bitmap)
    bitmap.font.size = 18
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
    return unless DamageCalc.party_battle && DamageCalc.enabled?
    changed = DamageCalc.dc_handleHotkeys(DamageCalc.party_battle)
    pbRefresh if !changed.nil?
  end
end

# MENU OPTION
# menu
class PokemonOptions
  attr_accessor :damageCalc # 0 -> on, 1 -> off
  attr_accessor :damageCalcSide # 0 -> both, 1 -> only our attacks, 2 -> only enemy attack
  attr_accessor :damageCalcSyncIncoming # 0 -> In doubles, show strongest incoming attack separately, 1 -> In doubles shows the same incoming attack against both pokemon
  attr_accessor :damageCalcHideIncoming # 0 -> In doubles, starts showing incoming as max damage, 1 -> Starts not showing incoming

  # initialize default
  alias old_fixMissingValues fixMissingValues unless method_defined?(:old_fixMissingValues)
  def fixMissingValues
    old_fixMissingValues
    @damageCalc = 0 if @damageCalc.nil? # on by default
    @damageCalcSide = 0 if @damageCalcSide.nil? # both by default
    @damageCalcSyncIncoming = 0 if @damageCalcSyncIncoming.nil? # Separate by default
    @damageCalcHideIncoming = 0 if @damageCalcHideIncoming.nil? # Show by default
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
    return ret
  end
end
