Scriptname WGRMCMScript extends SKI_ConfigBase  
    ;yes I copied this from the old mod, sue me

Event OnPageReset(string page)
    maxXP = WGRMaxXP.GetValueInt()
    minScale = WGRMinScale.GetValue()
    maxScale = WGRMaxScale.GetValue()
    cameraBoost = WGRCameraFix.GetBoostPerExtraScale()
    cameraOffsetXInfluence = WGRCameraFix.GetOffsetXGrowthInfluence()
    cameraOffsetZBoost = WGRCameraFix.GetOffsetZHeightBoost()
    cameraAutoAdjust = WGRCameraFix.GetAutoAdjustEnabled()
    fallHeightScale = WGRCameraFix.GetFallHeightScaleEnabled()

    SetCursorFillMode(TOP_TO_BOTTOM)

    AddTextOptionST("XP_Text", "Current XP", WGRXP.GetValue() + "/" + WGRMaxXP.GetValueInt()) ;prints current XP value
    AddToggleOptionST("Toggle_Rec", "Limit to recommended", recMode) ;keeps the options limited to recommended values
    AddSliderOptionST("Adjust_XP", "Maximum XP", maxXP, "{0}") ;adjusts the maximum xp required to hit max size
    AddSliderOptionST("Adjust_MinScale", "Minimum Scale", minScale, "{2}") ;minimum size
    AddSliderOptionST("Adjust_MaxScale", "Maximum Scale", maxScale, "{2}") ;maximum size
    AddTextOptionST("Reset_XP", "Reset XP", "") ;button to reset xp to 0
	;AddToggleOptionST("Debug_AddXP", "Add XP", false) ;manually adds xp for debugging purposes
	SetCursorPosition(1)
    if WGRIsBuffModInstalled.GetValue() >= 1
        AddToggleOptionST("Toggle_WolfBuff", "Size Buff", WGREnableBuffs.GetValue())
    else
        AddToggleOptionST("Toggle_WolfBuffFake", "Size Buff", false, OPTION_FLAG_DISABLED)
    endif
    AddHeaderOption("Automatic Camera (WGRCameraFix)")
    AddToggleOptionST("Toggle_CameraAutoAdjust", "Auto-Adjust Camera", cameraAutoAdjust)
    AddSliderOptionST("Adjust_CameraBoost", "Camera Zoom-Out Boost", cameraBoost, "{2}")
    AddSliderOptionST("Adjust_CameraOffsetXInfluence", "Camera Shoulder Offset Growth", cameraOffsetXInfluence, "{2}")
    AddSliderOptionST("Adjust_CameraOffsetZBoost", "Camera Height Boost Per Scale", cameraOffsetZBoost, "{1}")
    AddTextOptionST("Reset_CameraTrueDefault", "Reset Camera to True Default", "")
    AddTextOptionST("Reset_CameraCurrentExpected", "Reset Camera to Current Expected", "")
    AddHeaderOption("Fall Damage (WGRCameraFix)")
    AddToggleOptionST("Toggle_FallHeightScale", "Scale Fall Damage Threshold", fallHeightScale)
EndEvent

; Root-state stubs so state-scoped MCM callbacks below can override them per Papyrus rules.
Function OnHighlightST()
EndFunction
Function OnSelectST()
EndFunction
Function OnDefaultST()
EndFunction
Function OnSliderOpenST()
EndFunction
Function OnSliderAcceptST(float value)
EndFunction

State XP_Text
    Function OnHighlightST()
        setInfoText("You gain XP whenever you get werewolf XP")
    EndFunction
EndState

State Toggle_Rec
    Function OnSelectST()
        recMode = !recMode
        SetToggleOptionValueST(recMode)
    EndFunction
    Function OnHighlightST()
        setInfoText("Limits scales to realistic and less buggy values.\nTurn off to go as big or small as Skyrim supports.")
    EndFunction
    Function OnDefaultST()
        recMode = true
        SetToggleOptionValueST(recMode)
    EndFunction
EndState

State Adjust_XP
    Function OnSliderOpenST()
		SetSliderDialogStartValue(maxXP)
		SetSliderDialogDefaultValue(100)
        if recMode
            SetSliderDialogRange(1, 1000)
        else
            SetSliderDialogRange(1, maxScale)
        endif
		SetSliderDialogInterval(1)
	EndFunction
	Function OnSliderAcceptST(float value)
		maxXP = value as int
		SetSliderOptionValueST(maxXP)
		WGRMaxXP.SetValue(maxXP)
        SetPlayerSize()
    EndFunction
	Function OnDefaultST()
		maxXP = 100
		SetSliderOptionValueST(maxXP)
		WGRMaxXP.SetValue(maxXP)
        SetPlayerSize()
    EndFunction
	Function OnHighlightST()
	    setInfoText("Set the amount of feedings required to reach maximum size.")
    EndFunction
EndState

State Adjust_MinScale
    Function OnSliderOpenST()
		SetSliderDialogStartValue(minScale)
        SetSliderDialogDefaultValue(1)
        if recMode
            SetSliderDialogRange(1, maxScale)
            SetSliderDialogInterval(0.01)
        else
            SetSliderDialogRange(0.5,maxScale)
		    SetSliderDialogInterval(0.01)
        endif
	EndFunction
	Function OnSliderAcceptST(float value)
		minScale = value
		SetSliderOptionValueST(minScale, "{2}")
		WGRMinScale.SetValue(minScale)
        SetPlayerSize()
    EndFunction
	Function OnDefaultST()
		minScale = 1
		SetSliderOptionValueST(minScale, "{2}")
		WGRMinScale.SetValue(minScale)
        SetPlayerSize()
    EndFunction
	Function OnHighlightST()
	    setInfoText("Your minimum scale in werewolf form. 1 is default scale.")
    EndFunction
EndState

State Adjust_MaxScale
    Function OnSliderOpenST()
		SetSliderDialogStartValue(maxScale)
        SetSliderDialogDefaultValue(1.2)
        if recMode
    		SetSliderDialogRange(minScale, 1.5)
            SetSliderDialogInterval(0.01)
        else
            SetSliderDialogRange(minScale, 1000000) ; Uncapped: was hard-limited to 10, raised so "Limit to recommended" being off is truly unlimited in practice.
            SetSliderDialogInterval(0.01)
        endif
	EndFunction
	Function OnSliderAcceptST(float value)
		maxScale = value
		SetSliderOptionValueST(maxScale, "{2}")
		WGRMaxScale.SetValue(maxScale)
        SetPlayerSize()
    EndFunction
	Function OnDefaultST()
		maxScale = 1.2
		SetSliderOptionValueST(maxScale, "{2}")
		WGRMaxScale.SetValue(maxScale)
        SetPlayerSize()
    EndFunction
	Function OnHighlightST()
	    setInfoText("The largest your body will grow. 1.5 is 50% larger. Uncapped (Limit to recommended off) allows up to 1,000,000.")
    EndFunction
EndState

State Reset_XP
    Function OnSelectST()
        string confirmMessage
        confirmMessage="Are you sure you want to reset your XP to 0, and your size to its minimum value?"
        bool continue=ShowMessage(confirmMessage, true, "Yes", "No")
        if (continue)
            WGRXP.SetValue(0)
            WGRTargetScale.SetValue(WGRMinScale.GetValue())
            SetPlayerSize()
        endif
        ForcePageReset()
	EndFunction
	Function OnHighlightST()
		setInfoText("Resets your XP to 0 and your size to its minimum value.")
    EndFunction
EndState

State Debug_AddXP
    Function OnSelectST()
        WGRXP.SetValue(WGRXP.GetValue() + 1)
        SetPlayerSize()
        ForcePageReset()
	EndFunction
	Function OnHighlightST()
		setInfoText("Adds an experience point for testing.")
    EndFunction
	Function OnDefaultST()
		SetToggleOptionValueST(false)
    EndFunction
EndState

State Toggle_RandWolves
	Function OnSelectST()
		if (WGRRandomWolves.GetValue()==0)
			WGRRandomWolves.SetValue(1)
		else
			WGRRandomWolves.SetValue(0)
		endif
		SetToggleOptionValueST(WGRRandomWolves.GetValue())
	EndFunction
	Function OnHighlightST()
		setInfoText("Werewolves you encounter in the wild will have random sizes from 0.9 to 1.5")
    EndFunction
	Function OnDefaultST()
		SetToggleOptionValueST(WGRRandomWolves.GetValue())
    EndFunction
EndState

State Toggle_WolfBuff
	Function OnSelectST()
		if (WGREnableBuffs.GetValue()==0)
			WGREnableBuffs.SetValue(1)
		else
			WGREnableBuffs.SetValue(0)
		endif
		SetToggleOptionValueST(WGREnableBuffs.GetValue())
	EndFunction
	Function OnHighlightST()
		setInfoText("Grants buffs to your health, stamina, and damage based on your xp")
    EndFunction
	Function OnDefaultST()
		SetToggleOptionValueST(WGREnableBuffs.GetValue())
    EndFunction
EndState

State Toggle_RandWolvesFake
    Function OnHighlightST()
        setInfoText("Requires the 'Random Werewolf Size' patch from Nexus")
    EndFunction
EndState

State Toggle_WolfBuffFake
    Function OnHighlightST()
        setInfoText("Requires the 'Size Buff' patch from Nexus")
    EndFunction
EndState

State Adjust_CameraBoost
    Function OnSliderOpenST()
        SetSliderDialogStartValue(cameraBoost)
        SetSliderDialogDefaultValue(0.5)
        SetSliderDialogRange(0.0, 50.0)
        SetSliderDialogInterval(0.5)
    EndFunction
    Function OnSliderAcceptST(float value)
        cameraBoost = value
        SetSliderOptionValueST(cameraBoost, "{2}")
        WGRCameraFix.SetBoostPerExtraScale(cameraBoost)
    EndFunction
    Function OnDefaultST()
        cameraBoost = 0.5
        SetSliderOptionValueST(cameraBoost, "{2}")
        WGRCameraFix.SetBoostPerExtraScale(cameraBoost)
    EndFunction
    Function OnHighlightST()
        setInfoText("How far the camera automatically pulls back per point of extra scale above 1.0. Higher = camera sits further away as you grow.")
    EndFunction
EndState

State Adjust_CameraOffsetXInfluence
    Function OnSliderOpenST()
        SetSliderDialogStartValue(cameraOffsetXInfluence)
        SetSliderDialogDefaultValue(0.35)
        SetSliderDialogRange(0.0, 2.0)
        SetSliderDialogInterval(0.05)
    EndFunction
    Function OnSliderAcceptST(float value)
        cameraOffsetXInfluence = value
        SetSliderOptionValueST(cameraOffsetXInfluence, "{2}")
        WGRCameraFix.SetOffsetXGrowthInfluence(cameraOffsetXInfluence)
    EndFunction
    Function OnDefaultST()
        cameraOffsetXInfluence = 0.35
        SetSliderOptionValueST(cameraOffsetXInfluence, "{2}")
        WGRCameraFix.SetOffsetXGrowthInfluence(cameraOffsetXInfluence)
    EndFunction
    Function OnHighlightST()
        setInfoText("How much the camera's side (shoulder) offset grows with your scale. 0 = stays at vanilla offset, 1 = grows fully proportional to size.")
    EndFunction
EndState

State Adjust_CameraOffsetZBoost
    Function OnSliderOpenST()
        SetSliderDialogStartValue(cameraOffsetZBoost)
        SetSliderDialogDefaultValue(100.0)
        SetSliderDialogRange(0.0, 300.0)
        SetSliderDialogInterval(1.0)
    EndFunction
    Function OnSliderAcceptST(float value)
        cameraOffsetZBoost = value
        SetSliderOptionValueST(cameraOffsetZBoost, "{1}")
        WGRCameraFix.SetOffsetZHeightBoost(cameraOffsetZBoost)
    EndFunction
    Function OnDefaultST()
        cameraOffsetZBoost = 100.0
        SetSliderOptionValueST(cameraOffsetZBoost, "{1}")
        WGRCameraFix.SetOffsetZHeightBoost(cameraOffsetZBoost)
    EndFunction
    Function OnHighlightST()
        setInfoText("How many units the camera rises per 1.0 of extra scale. Increase this to raise the crosshair toward eye height. Default 100 = rises 1030 units at scale 11.3.")
    EndFunction
EndState

State Toggle_FallHeightScale
    Function OnSelectST()
        fallHeightScale = !fallHeightScale
        SetToggleOptionValueST(fallHeightScale)
        WGRCameraFix.SetFallHeightScaleEnabled(fallHeightScale)
    EndFunction
    Function OnDefaultST()
        fallHeightScale = true
        SetToggleOptionValueST(fallHeightScale)
        WGRCameraFix.SetFallHeightScaleEnabled(fallHeightScale)
    EndFunction
    Function OnHighlightST()
        setInfoText("When on (default), the minimum fall height before taking damage scales with your size. Without this, a fall that's trivial for a giant werewolf still deals full damage because the engine measures raw world units.")
    EndFunction
EndState

State Toggle_CameraAutoAdjust
    Function OnSelectST()
        cameraAutoAdjust = !cameraAutoAdjust
        SetToggleOptionValueST(cameraAutoAdjust)
        WGRCameraFix.SetAutoAdjustEnabled(cameraAutoAdjust)
    EndFunction
    Function OnDefaultST()
        cameraAutoAdjust = true
        SetToggleOptionValueST(cameraAutoAdjust)
        WGRCameraFix.SetAutoAdjustEnabled(cameraAutoAdjust)
    EndFunction
    Function OnHighlightST()
        setInfoText("When on (default), the camera is automatically kept at the correct zoom distance and framing for your current scale every frame. Manual mouse-wheel zoom will NOT be respected while this is on. Turn off for full manual scroll control. The reset buttons below also turn this off automatically.")
    EndFunction
EndState

State Reset_CameraTrueDefault
    Function OnSelectST()
        WGRCameraFix.ResetToTrueDefault()
        ; The DLL turns off auto-adjust before applying the snap so the hook
        ; doesn't overwrite it the very next frame. Sync the local variable and
        ; refresh the page so the toggle shows the updated state.
        cameraAutoAdjust = WGRCameraFix.GetAutoAdjustEnabled()
        ForcePageReset()
    EndFunction
    Function OnHighlightST()
        setInfoText("Snaps the camera back to Skyrim's unmodified default zoom and framing, ignoring your current scale entirely. Also turns Auto-Adjust OFF so the snap sticks.")
    EndFunction
EndState

State Reset_CameraCurrentExpected
    Function OnSelectST()
        WGRCameraFix.ResetToCurrentExpected()
        ; The DLL turns off auto-adjust after the snap so the user gets manual
        ; scroll control instead of the hook locking the camera back each frame.
        ; Sync the local variable and refresh the page.
        cameraAutoAdjust = WGRCameraFix.GetAutoAdjustEnabled()
        ForcePageReset()
    EndFunction
    Function OnHighlightST()
        setInfoText("Snaps the camera to the scale-correct distance for your current size, then turns Auto-Adjust OFF so you can scroll freely from that position.")
    EndFunction
EndState

Function SetPlayerSize()

    float scaleDiff = WGRMaxScale.GetValue() - WGRMinScale.GetValue()
    float scaleMult = scaleDiff * ((WGRXP.GetValue() / WGRMaxXP.GetValue())/scaleDiff)
    float newScale = WGRMinScale.GetValue() + (scaleMult * (WGRMaxScale.GetValue() - WGRMinScale.GetValue()))
    
    if PlayerRef.GetRace() == WerewolfBeastRace
        PlayerRef.SetScale(newScale)
        Game.UpdateThirdPerson() ; Auto-refresh the camera whenever the MCM sliders change the size live.
    endif

    WGRBuffTier.SetValue(Math.Ceiling((WGRXP.GetValue() / WGRMaxXP.GetValue()) * 10))

    WGRTargetScale.SetValue(newScale)
EndFunction

bool recMode = true
int maxXp
float minScale
float maxScale
float cameraBoost
float cameraOffsetXInfluence
float cameraOffsetZBoost
bool cameraAutoAdjust
bool fallHeightScale

Actor Property PlayerRef Auto
Race Property WerewolfBeastRace Auto
GlobalVariable Property WGRBuffTier Auto
GlobalVariable Property WGRXP Auto
GlobalVariable Property WGRMaxXP Auto
GlobalVariable Property WGRMinScale Auto
GlobalVariable Property WGRMaxScale Auto
GlobalVariable Property WGRTargetScale Auto
GlobalVariable Property WGRRandomWolves Auto
GlobalVariable Property WGREnableBuffs Auto
GlobalVariable Property WGRIsRandomWerewolvesInstalled Auto
GlobalVariable Property WGRIsBuffModInstalled Auto