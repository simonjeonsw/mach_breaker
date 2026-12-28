--!strict
local storage = game:GetService("ReplicatedStorage")
local translator = require(storage.Shared.MathCore.LocaleText)
local override = if game:GetService("RunService"):IsStudio()
	then storage:GetAttribute("QA_Locale")
	else nil
return translator(
	if type(override) == "string"
		then override
		else game:GetService("LocalizationService").RobloxLocaleId
)
