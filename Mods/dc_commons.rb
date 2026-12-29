# this file includes the damage calculation and other miscellaneous helper functions
# the main damage calculation function is dc_getDamageRanges which sets up the edge cases and invokes move.pbCalcDamage
# to perform the calculation

module DamageCalc
  class << self
    attr_accessor :active
    attr_accessor :force_crit
    attr_accessor :last_range
  end
  self.active = false
  self.force_crit = nil
  self.last_range = nil

  # create a list of opponents and their non status moves 
  # eg. if facing Fluttermane and Alolan-Ninetails (with encore and aurora veil),
  # this function might return [[Fluttermane, Moonblast], [Fluttermane, Shadow Ball], [Fluttermane, Psyshock], [Fluttermane, Power Gem], [Alolan-Ninetails, Dazzling Gleam], [Alolan-Ninetails, Blizzard] 
  # note: it stores the objects, to get the string, do opp.name or move.name
  def self.dc_enemyMoves(battle, enemy_mega_z = false, include_allies = false)
    list = []
    return list unless !battle.nil?
    [1, 3].each do |i|
      opp = battle.battlers[i]
      next if opp.nil? || !opp.pokemon || opp.isFainted?
      use_z = enemy_mega_z && (battle.pbCanZMove?(i)) # check if opp can z
      opp = DamageCalc.dc_makeMegaBattler(battle, opp) if enemy_mega_z && (battle.pbCanMegaEvolve?(i)) # change opp to mega if it can mega
      opp.moves.each_with_index do |m, idx|
        m = opp.zmoves[idx] if use_z && opp.pbCompatibleZMoveFromMove?(idx, true) && opp.zmoves && opp.zmoves[idx] # change enemy moves to z 
        next if m.nil? || m.pbIsStatus?
        list.push([opp, m])
      end
    end
    # for double battle, if ally has move that hits all enemies, add that to the list too
    if include_allies && battle.doublebattle
      [0, 2].each do |i|
        ally = battle.battlers[i]
        next if ally.nil? || !ally.pokemon || ally.isFainted?
        if battle.megaEvolution[0][battle.pbGetOwnerIndex(i)] == i || # if first ally is mega toggled, make mega
            enemy_mega_z && battle.aiControlled?(i) && (battle.pbCanMegaEvolve?(i)) # if ally is ai controlled and can mega, make mega
          ally = DamageCalc.dc_makeMegaBattler(battle, ally) 
        end
        ally.moves.each do |m|
          next if m.nil? || m.pbIsStatus? || ally.pbTarget(m) != :AllNonUsers
          list.push([ally, m])
        end
      end
    end
    return list
  end

  # calculation requires that pokemon are battlers, this function takes a non battler pokemon and turns them into battlers used for party menu 
  # much of the code is adapted from Battle_AI.rb
  # right now just pretends the new battler is in slot 0, this could be changed to be more accurate (eg. if an active pokemon in slot 0 or 2 has friend guard, etc
  def self.dc_makePartyBattler(battle, pkmn, party_idx, slot = 0)
    # dont update active party members
    [0, 2].each do |i|
      b = battle.battlers[i]
      return b if b && b.pokemon == pkmn
    end

    # for non active members
    pkmn_tmp = pkmn.clone # clone so it doesn't do anything to the pokemon
    fb = PokeBattle_Battler.new(battle, slot, true) 
    fb.pbInitPokemon(pkmn_tmp, party_idx)
    fb.pbInitEffects(batonpass: false, fakebattler: true) # doesn't account for stat boosts upon switching in (maybe should set batonpass true?)
    fb.originalpokemon = pkmn # for accessing permanent effects from Battle_AI.rb
    return fb
  end

  # makes a battler its mega to preview calculations with its mega stats before it actually evolves
  # code from Battle_AI#checkMega
  def self.dc_makeMegaBattler(battle, battler)
    return battler unless !battler.nil? && battler.pokemon && (battler.hasMega?) && (!battler.isMega?)
    fb = battle.ai.pbCloneBattler(battler.index, sourceBattler: battler)
    fb.pokemon.makeMega # changes stats and ability to mega
    fb.form = fb.pokemon.form
    fb.pbUpdate(true, fakebattler: true)
    return fb
  end

  # set weather when previewing if mega has weather ability
  def self.dc_megaWeather(battle, attacker, opponent, old_battlers)
    weather_effect_map = {}
    weather_effect_map[:DROUGHT] = [:SUNNYDAY, false]
    weather_effect_map[:DRIZZLE] = [:RAINDANCE, false]
    weather_effect_map[:SANDSTREAM] = [:SANDSTORM, false]
    weather_effect_map[:SNOWWARNING] = [:SNOW, false]
    weather_effect_map[:DELTASTREAM] = [:STRONGWINDS, true]
    [attacker, opponent].compact.sort_by { |b| -b.speed }.each do |b| # fastest first
      curr = battle.battlers[b.index]
      # see getDamagesRanges for old_battlers. only go on if the current on field pokemon is not mega and the preview pokemon (b) is mega
      next unless old_battlers.key?(b.index) 
      next if weather_effect_map[b.ability].nil?
      weather, is_primal = weather_effect_map[b.ability]
      next unless battle.canSetWeather?(weather, primal: is_primal)
      battle.weather = weather
      if b.ability == :DELTASTREAM
        battle.state.effects[:DeltaStream] = true 
        battle.state.effects[:HarshSunlight] = false 
        battle.state.effects[:HeavyRain] = false 
      end
    end
  end

  # CALCULATION
  # HELPER FUNCTIONS 
  # returns range [low, no_roll, high] for a single hit
  def self.dc_calcSingleHit(move, attacker, opponent, hitnum = 0)
    DamageCalc.last_range = nil
    if move.function == 0x16E # spectral thief
      dmg = PokeBattle_Move.instance_method(:pbCalcDamage).bind(move).call(attacker, opponent, hitnum)
    else 
      dmg = move.pbCalcDamage(attacker, opponent, hitnum)
    end
    # if pbCalcDamage doesn't use pbCalcTotalDamage, (eg. immune) then last_range is still nil so want to take dmg
    range = DamageCalc.last_range || [dmg, dmg, dmg]  

    # if rolls fixed (no roll or concert field)
    if move.battle.FE == :CONCERT1 # concert 1, min roll
      range = [range[0]]*3
    elsif move.battle.FE == :CONCERT4 # concert 4, max roll
      range = [range[2]]*3
    elsif $game_switches[:No_Damage_Rolls] && !move.battle.isOnline? # no roll active
      range = [range[1]]*3
    end

    return range
  end

  # returns range [low, no_roll, high] for multihit 
  # much of the code is taken from Battle_MoveEffects.rb
  def self.dc_calcMultiHit(move, attacker, opponent, min_hits, max_hits)
    # set up variable base power multi hit
    if move.function == 0x0BF # triple axel, triple kick multihit moves that change base power
      move.calcbasedmg = (attacker.crested == :LUVDISC) ? [attacker.happiness, 250].min : move.basedamage
    elsif move.function == 0x0C1 # beatup
      move.participants = attacker.pbBeatUpParty
    end
    # start calc
    low = 0
    no_roll = 0
    high = 0
    # for multihit, calc shows low is lowest roll, minimum hits - high shows max roll, max hits
    # no roll shows no roll, min hits - no roll, max hits
    for hitnum in 0...max_hits
      low_single, no_roll_single, high_single = dc_calcSingleHit(move, attacker, opponent, hitnum)
      if hitnum < min_hits
        low += low_single
        no_roll += no_roll_single
      end
      high += high_single
    end
    return [low, no_roll, high]
  end
  
  # uses above helper functions to calculate damage return [low, no_roll, high]
  def self.dc_calc(move, attacker, opponent, min_hits, max_hits, var_base, force_crit)
    DamageCalc.force_crit = force_crit
    return dc_calcMultiHit(move, attacker, opponent, min_hits, max_hits) if var_base.nil?
    if var_base[0] == var_base[1] && var_base[1] == var_base[2] # if concert or luvdisc
      move.calcbasedmg = var_base[0]
      return dc_calcMultiHit(move, attacker, opponent, min_hits, max_hits)
    else 
      move.calcbasedmg = var_base[0]
      low = dc_calcMultiHit(move, attacker, opponent, min_hits, max_hits)[0]
      move.calcbasedmg = var_base[1]
      no_roll = dc_calcMultiHit(move, attacker, opponent, min_hits, max_hits)[1]
      move.calcbasedmg = var_base[2]
      high = dc_calcMultiHit(move, attacker, opponent, min_hits, max_hits)[2]
      return [low, no_roll, high]
    end
  end

  # return range [low_base, mid_base, high_base] of base power for variable base power moves or nil for other moves 
  # mid_base is not used its just there to keep the same format [low, no_roll, high]
  # much of the code is taken from Battle_MoveEffects.rb
  def self.dc_variableBasePower(move, attacker)
    luvdisc = [attacker.happiness || 0, 250].min
    if move.function == 0x094 # present
      return attacker.crested == :LUVDISC ? [0, luvdisc, luvdisc] : [0, 80, 120] # 0 because present can heal
    elsif move.function == 0x095 # magnitude
      return [luvdisc, luvdisc, luvdisc] if attacker.crested == :LUVDISC
      return [10, 10, 10] if move.battle.FE == :CONCERT1
      return [150, 150, 150] if move.battle.FE == :CONCERT4
      return [10, 70, 150]
    elsif move.function == 0x202 # fever pitch
      return [luvdisc, luvdisc, luvdisc] if attacker.crested == :LUVDISC
      return [40, 40, 40] if move.battle.FE == :CONCERT1
      return [130, 130, 130] if move.battle.FE == :CONCERT4
      return [40, 70, 130]
    end
    return nil
  end

  # MAIN CALCULATOR FUNCTION (this function is what others use)
  # input: a move, battler (attacker), and battler (opponent)
  #
  # first sets up the calculation, then call helper function: 
  # dc_calc -> dc_calcMultiHit -> dc_calcSingleHit -> move.pbCalcDamage(attacker, opponent) 
  #
  # move.pbCalcDamage from Script/Battle_Move.rb does the calculation and  
  # places 3 values [low, no_roll, high] into DamageCalc.last_range
  #
  # this chain of functions returns 3 values [low, no_roll, high] 
  # output: return list of 6 values: [low, no_roll, high, low_crit, no_roll_crit, high_crit]
  def self.dc_getDamageRanges(move, attacker, opponent)
    # return 0 if status
    if move.nil? || opponent.nil? || opponent.isFainted? || move.pbIsStatus? || attacker.index == opponent.index
      return [0, 0, 0, 0, 0, 0]
    end
    # return 0 if protect from Battler#pbSuccessCheck
    if move.canProtect? && !move.zmove && !move.unseenFistCheck(attacker) && !(move.move == :KOWTOWCLEAVE && move.battle.FE == :CHESS)
      if opponent.effects[:Protect] || opponent.pbOwnSide.effects[:MatBlock] ||
          (opponent.pbOwnSide.effects[:WideGuard] && [:AllOpposing, :AllNonUsers].include?(attacker.pbTarget(move))) ||
          opponent.pbOwnSide.effects[:QuickGuard] && move.priorityCheck(attacker) > 0
        return [0, 0, 0, 0, 0, 0] 
      end
    end
    # store old values to restore at the end since it may be changed during calculation (eg. protean types)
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
    old_surging = attacker.effects[:SurgingBlessing]
    old_participants = move.participants
    # protean libero
    old_type1 = attacker.type1
    old_type2 = attacker.type2
    # mega weather
    old_weather = move.battle.weather
    old_delta_stream = move.battle.state.effects[:DeltaStream]
    old_harsh_sunlight = move.battle.state.effects[:HarshSunlight] 
    old_heavy_rain = move.battle.state.effects[:HeavyRain] 
    old_battlers = {}

    # begin setup for calculation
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

      # if previewing mega, b is the cloned mega pokemon and curr is the current on field pokemon. 
      # for calc if we're previewing the mega, set the on field pokemon to the mega'ed clone so their abilities are updated to their mega
      [attacker, opponent].each do |b| 
        curr = move.battle.battlers[b.index] 
        if curr && b.isMega? && !curr.isMega?
          old_battlers[b.index] = curr
          move.battle.battlers[b.index] = b
        end
      end

      # apply weather for mega preview
      dc_megaWeather(move.battle, attacker, opponent, old_battlers)

      # check immunities
      hitflags = [:Success]
      move.pbTypeImmunities(attacker, [opponent], hitflags)
      if (hitflags.first != :Success || 
          (move.bulletMove? && (opponent.ability == :BULLETPROOF && !opponent.moldbroken)) || 
          (!attacker.pbIsOpposing?(opponent.index) && opponent.ability == :TELEPATHY && !opponent.moldbroken) ||
          (move.battle.pbWeather(attacker) == :SUNNYDAY && move.battle.state.effects[:HarshSunlight] && move.pbType(attacker) == :WATER) ||
          (move.battle.pbWeather(attacker) == :RAINDANCE && move.battle.state.effects[:HeavyRain] && move.pbType(attacker) == :FIRE))
        return [0, 0, 0, 0, 0, 0]
      end
      
      # psywave mid is not used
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

      # protean libero
      type = move.pbType(attacker)
      protean = ([:PROTEAN, :LIBERO].include?(attacker.ability) && (Gen < 9 || !attacker.effects[:ProteanUsed])) ||
        (attacker.crested == :GOTHITELLE && [:PSYCHIC, :DARK].include?(type)) ||
      (attacker.crested == :REUNICLUS && ((move.pbIsPhysical?(attacker) && type == :FIGHTING) || (move.pbIsSpecial?(attacker) && type == :PSYCHIC)))
      if protean
        attacker.type1 = move.pbType(attacker)
        attacker.type2 = nil
      end

      # spectral thief - from Battle_MoveEffects.rb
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

      # multi hit
      min_hits = attacker.pbGetHitNumber(move, norandomness: true)
      min_hits = 5 if [0x0C0, 0x307].include?(move.function) && attacker.crested == :LUVDISC # in Battle_MoveEffects luvdisc guarantees 5 hits 
      if [0x0C0, 0x307].include?(move.function) || attacker.effects[:CincCrest] # normal 5 hit multihit
        max_hits = 5
      elsif move.function == 0x50A # population bomb
        max_hits = 10
      else
        max_hits = min_hits # surging strike etc
      end

      # variable base power
      var_base = dc_variableBasePower(move, attacker)

      # crit rate
      crit_rate = move.pbCritRate?(attacker, opponent)

      # begin calc
      DamageCalc.active = true

      if crit_rate < 0 # can't crit
        no_crit = dc_calc(move, attacker, opponent, min_hits, max_hits, var_base, false)
        crit = no_crit
      elsif crit_rate >= 3 # guaranteed crit 
        crit = dc_calc(move, attacker, opponent, min_hits, max_hits, var_base, true)
        no_crit = crit
      else # calculate both crit and no crit
        no_crit = dc_calc(move, attacker, opponent, min_hits, max_hits, var_base, false)
        crit = dc_calc(move, attacker, opponent, min_hits, max_hits, var_base, true)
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
      attacker.effects[:SurgingBlessing] = old_surging
      move.participants = old_participants
      attacker.type1 = old_type1
      attacker.type2 = old_type2
      move.battle.weather = old_weather
      move.battle.state.effects[:DeltaStream] = old_delta_stream
      move.battle.state.effects[:HarshSunlight] = old_harsh_sunlight
      move.battle.state.effects[:HeavyRain] = old_heavy_rain
      old_battlers.each do |idx, original| 
        move.battle.battlers[idx] = original
      end
    end
  end
end

# OVERRIDES affects the game code
# sets up pbCalcTotalDamge to calculate low no roll and high when DamageCalc.active is true
# also allows force_crit to add 1.5x 
# this is called during move.pbCalcDamage(attacker, opponent)
alias old_calcTotalDamage pbCalcTotalDamage unless defined?(old_calcTotalDamage)
def pbCalcTotalDamage(
  damage, spread, bond, weather, glaive, crit, random,
  stab, type, burn, final, protect, opponent
)
  if !DamageCalc.active 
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

# updates DamageState if force_crit is active so that crit mechanics like ignoring screens, etc is factored into calc 
# otherwise crit calcs will just be a flat 1.5x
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


