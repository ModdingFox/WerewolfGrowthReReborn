Scriptname WGRCameraFix Hidden
;Native function bindings exposed by the WGRCameraFix.dll SKSE plugin.
;See the plugin's source (Plugin.cpp) for what these actually control.

float Function GetBoostPerExtraScale() global native
Function SetBoostPerExtraScale(float value) global native

float Function GetOffsetXGrowthInfluence() global native
Function SetOffsetXGrowthInfluence(float value) global native

float Function GetOffsetZHeightBoost() global native
Function SetOffsetZHeightBoost(float value) global native

bool Function GetAutoAdjustEnabled() global native
Function SetAutoAdjustEnabled(bool value) global native

bool Function GetFallHeightScaleEnabled() global native
Function SetFallHeightScaleEnabled(bool value) global native

Function ResetToTrueDefault() global native
Function ResetToCurrentExpected() global native
