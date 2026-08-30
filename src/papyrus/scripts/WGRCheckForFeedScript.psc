Scriptname WGRCheckForFeedScript extends ActiveMagicEffect  

Event OnEffectStart(Actor akTarget, Actor akCaster)
    if WGRFeedPoints.GetValue() < DLC1WerewolfFeedPoints.GetValue()
        xpDiff = DLC1WerewolfFeedPoints.GetValue() - WGRFeedPoints.GetValue()
    Else
        xpDiff = Math.Ceiling(WGRFeedPoints.GetValue() + 0.0001) - WGRFeedPoints.GetValue()
    endif

    WGRXP.SetValue(WGRXP.GetValue() + xpDiff)
    if WGRXP.GetValue() > WGRMaxXP.GetValue()
        WGRXP.SetValue(WGRMaxXP.GetValue())
    endif

    WGRBuffTier.SetValue(Math.Ceiling((WGRXP.GetValue() / WGRMaxXP.GetValue()) * 10))

    WGRFeedPoints.SetValue(DLC1WerewolfFeedPoints.GetValue())

    float scaleDiff = WGRMaxScale.GetValue() - WGRMinScale.GetValue()
    float scaleMult = scaleDiff * ((WGRXP.GetValue() / WGRMaxXP.GetValue())/scaleDiff)
    float newScale = WGRMinScale.GetValue() + (scaleMult * (WGRMaxScale.GetValue() - WGRMinScale.GetValue()))

    if akTarget.GetRace() == WerewolfRace
        akTarget.SetScale(newScale)
    Else
        akTarget.SetScale(1)
    endif
    if akTarget == Game.GetPlayer()
        Game.UpdateThirdPerson() ; Keep the camera framing synced every time feeding changes the player's size.
    endif
    WGRTargetScale.SetValue(newScale)
    Debug.Trace("WEREWOLF GROWTH: Target scale: " + newScale)
EndEvent

float xpDiff

GlobalVariable Property WGRBuffTier Auto
GlobalVariable Property WGRFeedPoints Auto
GlobalVariable Property WGRXP Auto
GlobalVariable Property WGRMaxXP Auto
GlobalVariable Property WGRMinScale Auto
GlobalVariable Property WGRMaxScale Auto
GlobalVariable Property WGRTargetScale Auto
GlobalVariable Property DLC1WerewolfFeedPoints Auto
Race Property WerewolfRace Auto