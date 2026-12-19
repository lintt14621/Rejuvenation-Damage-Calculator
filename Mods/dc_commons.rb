# todo: dynamic base power moves (present, magnitude)
#       multihit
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

  # calculation requires that pokemon are battlers, this function takes a non battler pokemon and turns them into battlers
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

  # takes a move, battler (attacker), and battler (opponent)
  # first sets up the calculation, then call move.pbCalcDamage(attacker, opponent) 
  # to place 3 values [low, no_roll, high] into DamageCalcCore.last_range
  # return list of 6 values: [low, no_roll, high, low_crit, no_roll_crit, high_crit]
  def self.dc_getDamageRanges(move, attacker, opponent)
    if move.nil? || opponent.nil? || opponent.isFainted? || move.pbIsStatus?
      return [0, 0, 0, 0, 0, 0]
    else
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
      old_participants = move.participants
      # protean libero
      old_type1 = attacker.type1
      old_type2 = attacker.type2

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

        # begin calc
        DamageCalc.active = true
        DamageCalc.last_range = nil
        # calc no_crit
        if crit_rate < 3 # if >= 3, guaranteed crit so skip this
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
        # calc crit
        if crit_rate >= 0 # if < 0 can't crit, skip
          DamageCalc.force_crit = true
          if move.function == 0x16E
            dmg_range = PokeBattle_Move.instance_method(:pbCalcDamage).bind(move).call(attacker, opponent)
          else # other
            dmg_range = move.pbCalcDamage(attacker, opponent)
          end
          crit = DamageCalc.last_range || [dmg_range, dmg_range, dmg_range]
        end

        # if guaranteed crit/no crit
        if crit_rate >= 3
          no_crit = crit
        elsif crit_rate < 0
          crit = no_crit
        end

        # if rolls fixed (no roll or concert field)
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
end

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

