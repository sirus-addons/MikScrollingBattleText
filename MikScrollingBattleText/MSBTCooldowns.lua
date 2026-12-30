-------------------------------------------------------------------------------
-- Title: Mik's Scrolling Battle Text Cooldowns
-- Author: Mikord
-------------------------------------------------------------------------------

-- Create module and set its name.
local module = {}
local moduleName = "Cooldowns"
MikSBT[moduleName] = module


-------------------------------------------------------------------------------
-- Imports.
-------------------------------------------------------------------------------

-- Local references to various modules for faster access.
local MSBTProfiles = MikSBT.Profiles
local MSBTTriggers = MikSBT.Triggers

-- Local references to various functions for faster access.
local string_gsub = string.gsub
local string_find = string.find
local string_format = string.format
local GetSpellCooldown = GetSpellCooldown
local EraseTable = MikSBT.EraseTable
local GetSkillName = MikSBT.GetSkillName
local DisplayEvent = MikSBT.Animations.DisplayEvent
local HandleCooldowns = MSBTTriggers.HandleCooldowns


-------------------------------------------------------------------------------
-- Constants.
-------------------------------------------------------------------------------

-- The minimum and maximum amount of time to delay between checking cooldowns.
local MIN_COOLDOWN_UPDATE_DELAY = 0.1
local MAX_COOLDOWN_UPDATE_DELAY = 5

-- Spell names.
local SPELL_COLD_SNAP		= GetSkillName(11958)
local SPELL_MIND_FREEZE		= GetSkillName(47528)
local SPELL_PREPARATION		= GetSkillName(14185)
local SPELL_READINESS		= GetSkillName(23989)

-- Death knight rune cooldown.
local RUNE_COOLDOWN = 10


-------------------------------------------------------------------------------
-- Private variables.
-------------------------------------------------------------------------------

-- Enable state.
local isEnabled

-- Dynamically created frame for receiving events.
local eventFrame

-- Player's class.
local playerClass
local _

-- Cooldown information.
local activeCooldowns = {}
local delayedCooldowns = {}
local resetAbilities = {}
local runeCooldownAbilities = {}

-- Used for timing between updates.
local updateDelay = MIN_COOLDOWN_UPDATE_DELAY
local lastUpdate = 0


-------------------------------------------------------------------------------
-- Event handlers.
-------------------------------------------------------------------------------

-- ****************************************************************************
-- Called when the player successfully casts a spell.
-- ****************************************************************************
local function OnSpellCast(spellName, spellID)
 if (spellID and spellID > 0) then
  spellName = GetSpellInfo(spellID) or spellName
 else
  spellID = nil
 end
 if (not spellName or spellName == "" or MSBTProfiles.currentProfile.cooldownExclusions[spellName]) then return end

 if (resetAbilities[spellName]) then
  for name, cooldown in pairs(activeCooldowns) do
   local _, duration = GetSpellCooldown(cooldown.key)
   if (not cooldown.charges and duration and duration <= 1.5) then activeCooldowns[name] = nil end
  end
 end

 local key = spellName
 if (string_find(key, "%(.+%)$")) then key = key .. "()" end
 if (not spellID) then
  local link = GetSpellLink(key)
  if (link) then spellID = tonumber(string.match(link, "spell:(%d+)")) end
 end
 delayedCooldowns[spellName] = spellID or key
 updateDelay = MIN_COOLDOWN_UPDATE_DELAY
 eventFrame:Show()
end


local function ReadCooldown(key)
 if (type(key) == "number") then
  local charges, maximum, start, duration = GetSpellCharges(key)
  if (charges and maximum and maximum > 0) then return start, duration, 1, charges, maximum end
 end
 return GetSpellCooldown(key)
end


local function ShowCooldown(spellName, key)
 local texture = GetSpellTexture(key)
 HandleCooldowns(spellName, texture)
 local eventSettings = MSBTProfiles.currentProfile.events.NOTIFICATION_COOLDOWN
 if (eventSettings and not eventSettings.disabled) then
  local message = string_gsub(eventSettings.message, "%%e", string_format("|cffff0000%s|r", spellName))
  DisplayEvent(eventSettings, message, texture)
 end
end


local function UpdateCharges(spellName, cooldown, charges, maximum)
 if (MSBTProfiles.currentProfile.cooldownExclusions[spellName]) then
  activeCooldowns[spellName] = nil
  return
 end
 if (not charges or not maximum or maximum <= 0 or charges < 0 or charges > maximum) then return end
 local recovered = maximum == cooldown.maximum and charges > cooldown.charges
 cooldown.charges, cooldown.maximum = charges, maximum
 if (charges == maximum) then activeCooldowns[spellName] = nil end
 if (recovered) then ShowCooldown(spellName, cooldown.key) end
end


local function OnSpellUpdateCooldown(retry, chargesChanged)
 if (chargesChanged) then
  for spellName, cooldown in pairs(activeCooldowns) do
   if (cooldown.charges and delayedCooldowns[spellName] ~= cooldown.key) then
    UpdateCharges(spellName, cooldown, GetSpellCharges(cooldown.key))
   end
  end
 end
 for spellName, key in pairs(delayedCooldowns) do
  local start, duration, enabled, charges, maximum = ReadCooldown(key)
  local active = activeCooldowns[spellName]
  if (active and active.key == key and active.charges) then
   UpdateCharges(spellName, active, charges, maximum)
  end
  if (MSBTProfiles.currentProfile.cooldownExclusions[spellName]) then
   delayedCooldowns[spellName] = nil
  elseif (enabled ~= 0 and enabled ~= false) then
   if (retry) then delayedCooldowns[spellName] = nil end
   if (start and duration and duration >= MSBTProfiles.currentProfile.cooldownThreshold and
       (not charges or charges < maximum) and
       not (playerClass == "DEATHKNIGHT" and duration == RUNE_COOLDOWN and not runeCooldownAbilities[spellName])) then
    delayedCooldowns[spellName] = nil
    activeCooldowns[spellName] = { key = key, charges = charges, maximum = maximum }
    eventFrame:Show()
   end
  end
 end
 updateDelay = MIN_COOLDOWN_UPDATE_DELAY
end


local function OnUpdate(this, elapsed)
 -- Increment the amount of time passed since the last update.
 lastUpdate = lastUpdate + elapsed

 -- Check if it's time for an update.
 if (lastUpdate >= updateDelay) then
  if (next(delayedCooldowns)) then OnSpellUpdateCooldown(true) end
  updateDelay = MAX_COOLDOWN_UPDATE_DELAY
  local currentTime = GetTime()
  for spellName, cooldown in pairs(activeCooldowns) do
   local start, duration, _, charges, maximum = ReadCooldown(cooldown.key)
   local remaining = start and duration and start + duration - currentTime
   if (MSBTProfiles.currentProfile.cooldownExclusions[spellName]) then
    activeCooldowns[spellName] = nil
   elseif (charges and cooldown.charges) then
    UpdateCharges(spellName, cooldown, charges, maximum)
   elseif (not remaining or cooldown.charges) then
    activeCooldowns[spellName] = nil
   elseif (remaining <= 0) then
    ShowCooldown(spellName, cooldown.key)
    activeCooldowns[spellName] = nil
   end
   if (activeCooldowns[spellName] and remaining and remaining < updateDelay) then updateDelay = remaining end
  end

  -- Ensure the update delay isn't less than the min value.
  if (updateDelay < MIN_COOLDOWN_UPDATE_DELAY) then updateDelay = MIN_COOLDOWN_UPDATE_DELAY end

  -- Hide the event frame if there are no active cooldowns so the OnUpdate events stop firing.
  -- This is done to keep the number of OnUpdate events down to a minimum for better performance.
  if (not next(activeCooldowns)) then eventFrame:Hide() end

  -- Reset the time since last update.
  lastUpdate = 0
 end
end


-- ****************************************************************************
-- Called when the events the module registered for occur.
-- ****************************************************************************
local function OnEvent(this, event, arg1, arg2, arg3, arg4, arg5)
 -- Successful spell casts.
 if (event == "UNIT_SPELLCAST_SUCCEEDED") then
  if (arg1 == "player") then
   local spellID = tonumber(arg5) or (not arg4 and tonumber(arg3))
   OnSpellCast(arg2, spellID)
  end
  
 -- Cooldown updates.  
 elseif (event == "SPELL_UPDATE_COOLDOWN" or event == "SPELL_UPDATE_CHARGES") then
  OnSpellUpdateCooldown(false, event == "SPELL_UPDATE_CHARGES")
 end
end


-- ****************************************************************************
-- Enables the module.
-- ****************************************************************************
local function Enable()
 if (isEnabled) then return end
 eventFrame:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
 eventFrame:RegisterEvent("SPELL_UPDATE_COOLDOWN")
 eventFrame:RegisterEvent("SPELL_UPDATE_CHARGES")
 isEnabled = true
end


-- ****************************************************************************
-- Disables the module.
-- ****************************************************************************
local function Disable()
 -- Stop receiving updates.
 if (not isEnabled) then return end
 eventFrame:Hide()
 eventFrame:UnregisterAllEvents()

 -- Clear the active and delayed cooldowns.
 EraseTable(activeCooldowns)
 EraseTable(delayedCooldowns)

 isEnabled = nil
end


-- ****************************************************************************
-- Enables or disables the module depending on active options.
-- ****************************************************************************
local function UpdateEnableState()
 -- Toggle the enable state depending on whether notifications are active or
 -- there are skill cooldown triggers.
 if (not MSBTProfiles.IsModDisabled() and (not MSBTProfiles.currentProfile.events.NOTIFICATION_COOLDOWN.disabled or
     MSBTTriggers.categorizedTriggers["SKILL_COOLDOWN"])) then
  Enable()
 else
  Disable()
 end
end


-------------------------------------------------------------------------------
-- Initialization.
-------------------------------------------------------------------------------

-- Create a frame to receive events.
eventFrame = CreateFrame("Frame")
eventFrame:Hide()
eventFrame:SetScript("OnEvent", OnEvent)
eventFrame:SetScript("OnUpdate", OnUpdate)

-- Get the player's class.
_, playerClass = UnitClass("player")

-- Specify the abilities that reset cooldowns.
resetAbilities[SPELL_COLD_SNAP] = true
resetAbilities[SPELL_PREPARATION] = true
resetAbilities[SPELL_READINESS] = true
 
-- Set the death knight abilities that are the same as the rune cooldown.
runeCooldownAbilities[SPELL_MIND_FREEZE] = true




-------------------------------------------------------------------------------
-- Module interface.
-------------------------------------------------------------------------------

-- Protected Functions.
module.Enable				= Enable
module.Disable				= Disable
module.UpdateEnableState	= UpdateEnableState