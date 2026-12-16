-- ~/xyj-bot/core/threat.lua
-- 通用 NPC vs 玩家战力评估模块（供强闯把守 NPC 与高阶任务准入复用）
local Threat = {
  cfg = {
    exp_ratio   = 1.20, -- 玩家武学需达到 NPC 的 1.2 倍
    dx_ratio    = 1.00, -- 玩家道行需不低于 NPC
    skill_ratio = 0.85, -- 玩家最高有效攻防/法术需达到 NPC 主技能的 85%
    kee_ratio   = 0.40, -- 玩家气血上限至少为 NPC 的 40%（防秒杀）
  },
}

local WEAPON_SLOTS = {
  "sword", "stick", "blade", "whip", "staff",
  "spear", "axe", "hammer", "fork", "mace", "rake",
}

local function player_best_offense()
  local sk = XYJ.skills
  if not sk or not sk.enabled then return 0, 0 end
  local best_lvl, best_eff = 0, 0
  for _, slot in ipairs(WEAPON_SLOTS) do
    local lvl = sk.level(slot)
    local eff = (sk.enabled[slot] and sk.enabled[slot].eff) or 0
    if lvl > best_lvl then best_lvl = lvl end
    if eff > best_eff then best_eff = eff end
  end
  local unarmed_eff = (sk.enabled.unarmed and sk.enabled.unarmed.eff) or 0
  local spells_eff  = (sk.enabled.spells  and sk.enabled.spells.eff)  or 0
  return best_lvl, math.max(best_eff, unarmed_eff, spells_eff)
end

-- npc_profile = {
--   name = "百花仙子", id = "baihua xianzi",
--   exp = 800000, dx_years = 1200, max_kee = 3000, eff_skill = 240,
--   exempt_family = "月宫", -- 可选：免检门派
--   no_kill = false,        -- true 表示高惩罚/不可杀，直接拒绝强闯
-- }
function Threat.can_beat(npc)
  if not npc then return false, { "缺少目标 NPC 战力档案" } end
  if npc.no_kill or npc.killable == false then
    return false, { string.format("【%s】属于门派师父/高危守卫，禁止自动强杀", npc.name or npc.id) }
  end

  local d = XYJ.status and XYJ.status.data
  if not d or d.updated_at == 0 then
    return false, { "尚未同步角色档案，请先执行 #sync" }
  end
  if npc.exempt_family and d.family == npc.exempt_family then
    return true, {}
  end

  local _, best_eff = player_best_offense()
  local c = Threat.cfg
  local reasons = {}

  local req_exp = math.floor((npc.exp or 0) * c.exp_ratio)
  local req_dx  = math.floor((npc.dx_years or 0) * c.dx_ratio)
  local req_eff = math.floor((npc.eff_skill or 0) * c.skill_ratio)
  local req_kee = math.floor((npc.max_kee or 0) * c.kee_ratio)

  if (d.exp or 0) < req_exp then
    table.insert(reasons, string.format("武学不足（需 %d，当前 %d）", req_exp, d.exp or 0))
  end
  if (d.daoxing_years or 0) < req_dx then
    table.insert(reasons, string.format("道行不足（需 %d 年，当前 %d 年）", req_dx, d.daoxing_years or 0))
  end
  if best_eff < req_eff then
    table.insert(reasons, string.format("主战有效技能不足（需 %d，当前 %d）", req_eff, best_eff))
  end
  if (d.max_kee or 0) < req_kee then
    table.insert(reasons, string.format("气血上限偏低（需 %d，当前 %d）", req_kee, d.max_kee or 0))
  end

  return (#reasons == 0), reasons
end

return Threat
