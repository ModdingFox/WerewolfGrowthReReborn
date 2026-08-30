Scriptname WGRMaintenanceScript extends ReferenceAlias  

Event OnInit()
    WGRTargetScale.SetValue(WGRMinScale.GetValue())
endEvent

Event OnPlayerLoadGame()
    PlayerRef.RemoveSpell(WGRCheckForFeedSpell)
    Utility.Wait(0.5)
    PlayerRef.AddSpell(WGRCheckForFeedSpell, false)
    ;if PlayerRef.GetRace() == WerewolfRace
    ;    PlayerRef.SetScale(WGRTargetScale.GetValue())
    ;endif
    Debug.Trace("WEREWOLF GROWTH: Reloaded feed detection spell")
endEvent

Event OnRaceSwitchComplete()
    if PlayerRef.GetRace() == WerewolfRace
        WGRNormalScale.SetValue(1);(PlayerRef.GetScale()/1.13); attempting to hard-code to fix a bug, use RaceMenu's scale feature to make yourself a different size.
        PlayerRef.SetScale(WGRTargetScale.GetValue())
    Else
        PlayerRef.SetScale(1);(WGRNormalScale.GetValue()); same reason
    endif
    Game.UpdateThirdPerson() ; Auto-refresh the 3rd-person camera framing to match the new scale, so players don't need to manually toggle POV or install a separate camera mod.
endEvent

Actor Property PlayerRef Auto
Spell Property WGRCheckForFeedSpell Auto
Race Property WerewolfRace Auto
GlobalVariable Property WGRTargetScale Auto
GlobalVariable Property WGRNormalScale Auto
GlobalVariable Property WGRMinScale Auto