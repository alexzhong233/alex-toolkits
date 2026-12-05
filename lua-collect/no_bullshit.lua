-- no_bullshit.lua : written by archwizard1204
-- Only on NexusMods, my profile page: https://www.nexusmods.com/users/154089548
-- version: 1.12

local npcList = {
    -- カムラ
    [1] = true,  -- 里長フゲン
    [3] = true,  -- 雑貨屋のカゲロウ
    [4] = true,  -- 茶屋のヨモギ
    [38] = true, -- ギルドマネージャー・ゴコク
    [67] = true, -- オトモ広場管理人シルベ
    -- エルガド
    [77] = true, -- 提督ガレアス
    [78] = true, -- 研究員バハリ
    [85] = true, -- 出張オトモ広場窓口のナギ
    [86] = true, -- 雑貨屋のオボロ
    [87] = true, -- 茶屋のアズキ
    [106] = true -- 船乗りのピンガル
}

local settings = {
    enable = true
}

local ctorActivated = false
local npcTalkMessageList = {}

local function getTalkTargetCtor(args)
    ctorActivated = true
    if settings.enable then
        local self = sdk.to_managed_object(args[2]) -- self
        if self ~= nil then
            if sdk.is_managed_object(self) then
                table.insert(npcTalkMessageList, self)
            end
        end
    end
end

local function getTalkTarget(args)
    if settings.enable and not ctorActivated then
        local self = sdk.to_managed_object(args[2]) -- self
        if self ~= nil then
            local npcId = self:call("get_NpcId")
            if npcList[npcId] then
                if sdk.is_managed_object(self) and not npcTalkMessageList[npcId] then
                    npcTalkMessageList[npcId] = self
                end
            end
        end
    end
    return sdk.PreHookResult.CALL_ORIGINAL
end

local function talkAction(npcTalkMessageCtrl)
    npcTalkMessageCtrl:call("resetTalkDispName")
    npcTalkMessageCtrl:call("executeTalkAction")
    npcTalkMessageCtrl:call("set_DetermineSpeechBalloonMessage", nil)
    npcTalkMessageCtrl:call("set_SpeechBalloonAttr", nil)
end

local function talkHandler(retval)
    if settings.enable then
        if npcTalkMessageList ~= nil then
            if ctorActivated then
                for i, v in pairs(npcTalkMessageList) do
                    if sdk.is_managed_object(v) then
                        local npcId = v:call("get_NpcId")
                        if npcList[npcId] then
                            talkAction(v)
                        end
                    end
                end
                ctorActivated = false
            else
                for i, v in pairs(npcTalkMessageList) do
                    talkAction(v)
                end
            end
            npcTalkMessageList = {}
        end
    end
    return retval
end

local function SaveSettings()
	json.dump_file("no_bullshit.json", settings)
end

local function LoadSettings()
	local loadedSettings = json.load_file("no_bullshit.json");
	if loadedSettings then
		settings = loadedSettings;
	end
end

re.on_draw_ui(function()
	local changed = false;

	if imgui.tree_node("No Bullshit") then

		changed, settings.enable = imgui.checkbox("Enabled", settings.enable);
		imgui.tree_pop()
	end
end)

re.on_config_save(function()
	SaveSettings()
end)

LoadSettings()

sdk.hook(sdk.find_type_definition("snow.npc.NpcTalkMessageCtrl"):get_method(".ctor"), getTalkTargetCtor, nil)

sdk.hook(sdk.find_type_definition("snow.npc.NpcTalkMessageCtrl"):get_method("start"), getTalkTarget, nil)

sdk.hook(sdk.find_type_definition("snow.npc.NpcTalkMessageCtrl"):get_method("onLoad"), getTalkTarget, nil)

sdk.hook(sdk.find_type_definition("snow.VillageMapManager"):get_method("getCurrentMapNo"), nil, talkHandler)