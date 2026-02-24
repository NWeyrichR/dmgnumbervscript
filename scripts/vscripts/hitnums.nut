// hitnums.nut (L4D2)
// Screen-space damage numbers with hit-point tracking (no instructor_hint).

::HN_ENABLED <- true;
::HN_DEBUG <- false;
::HN_ONLY_HOST <- false;       // true: only listen server host sees HUD numbers.
::HN_FALLBACK_CENTER <- true; // if HUD/projection fails, print in center.
::HN_FOLLOW_HIT <- true;      // true: place number near where shot hit.
::HN_COLOR_NORMAL <- "255 64 64 255";   // vermelho
::HN_COLOR_HEADSHOT <- "255 64 64 255"; // vermelho (igual ao normal)
::HN_HS_PREFIX <- ""; // sem prefixo
::HN_HS_BLINK <- false;   // sem blink no headshot
::HN_FORCE_BLINK_ALL <- true; // força blink (branco/vermelho) em todo hit

::HN_MAX_FLOATERS <- 4;
::HN_LIFE <- 0.65;
::HN_TICK <- 0.03;

::HN_BASE_X <- 0.50;
::HN_BASE_Y <- 0.62;
::HN_WIDTH <- 0.10;
::HN_HEIGHT <- 0.030;
::HN_RISE <- 0.08;
::HN_SPREAD <- 0.025;

::HN_FOV_X <- 90.0; // approximate horizontal FOV for projection.
::HN_FOV_Y <- 58.0; // approximate vertical FOV for 16:9.
::HN_AIM_BLEND <- 0.55; // 0.0 = sempre no centro, 1.0 = posição real completa.
::HN_AIM_OFFSET_X <- 0.0; // ajuste fino horizontal.
::HN_AIM_OFFSET_Y <- 0.0; // ajuste fino vertical.
::HN_VIEW_NORM_LIMIT <- 0.92; // menor = some mais cedo ao sair da visão
::HN_TRACE_MAX_DIST <- 220.0; // distância máxima entre trace e alvo para aceitar trace como hit real
::HN_MIN_X <- 0.04;
::HN_MAX_X <- 0.96;
::HN_MIN_Y <- 0.06;
::HN_MAX_Y <- 0.90;
::HN_DEG2RAD <- 0.01745329252;

::HN_HudReady <- false;
::HN_ThinkRunning <- false;
::HN_EventsRegistered <- false;
::HN_BaseFlags <- 0;
::HN_HideFlag <- 0;
::HN_BlinkFlag <- 0;
::HN_TextFlag <- 0;

::HN_HUDTable <- null;
::HN_Floaters <- [];
::HN_FieldNames <- [];
::HN_Slots <- [];
::HN_LastHitPos <- {};

function HN_Log(msg)
{
	if (!HN_DEBUG) return;
	printl("[hitnums] " + msg);
}

function HN_GetRootInt(name, fallback = 0)
{
	if (name in getroottable()) return getroottable()[name];
	return fallback;
}

function HN_Now()
{
	try { return Time(); } catch (e) {}
	return 0.0;
}

function HN_ShowCenter(msg)
{
	if (!HN_FALLBACK_CENTER) return;
	try { ScriptPrintMessageCenterAll(msg); } catch (e) {}
}

function HN_IsHeadshot(params)
{
	if ("headshot" in params && params.headshot) return true;
	if ("hitgroup" in params && params.hitgroup == 1) return true;
	return false;
}

function HN_Clamp(v, lo, hi)
{
	if (v < lo) return lo;
	if (v > hi) return hi;
	return v;
}

function HN_Dot(a, b)
{
	return (a.x * b.x) + (a.y * b.y) + (a.z * b.z);
}

function HN_Cross(a, b)
{
	return Vector(
		(a.y * b.z) - (a.z * b.y),
		(a.z * b.x) - (a.x * b.z),
		(a.x * b.y) - (a.y * b.x)
	);
}

function HN_LengthSq(v)
{
	return (v.x * v.x) + (v.y * v.y) + (v.z * v.z);
}

function HN_Normalize(v)
{
	local len = sqrt(HN_LengthSq(v));
	if (len <= 0.00001) return Vector(0, 0, 0);
	return Vector(v.x / len, v.y / len, v.z / len);
}

function HN_IsValidPlayer(p)
{
	return p != null && p.IsValid() && p.GetClassname() == "player";
}

function HN_IsHostPlayer(p)
{
	local host = null;
	try { host = GetListenServerHost(); } catch (e) {}
	return host != null && p == host;
}

function HN_ShouldDisplay(attacker)
{
	if (!HN_IsValidPlayer(attacker)) return false;
	if (!HN_ONLY_HOST) return true;
	return HN_IsHostPlayer(attacker);
}

function HN_GetUserKey(p)
{
	if (!HN_IsValidPlayer(p)) return "0";
	try { return p.GetPlayerUserId().tostring(); } catch (e) {}
	return p.GetEntityIndex().tostring();
}

function HN_EyePos(p)
{
	try { return p.EyePosition(); } catch (e) {}
	local o = p.GetOrigin();
	return Vector(o.x, o.y, o.z + 60.0);
}

function HN_EyeAngles(p)
{
	try { return p.EyeAngles(); } catch (e) {}
	try { return p.GetAngles(); } catch (e) {}
	return null;
}

function HN_Forward(p)
{
	local ang = HN_EyeAngles(p);
	if (ang == null) return Vector(1, 0, 0);
	try { return ang.Forward(); } catch (e) {}
	return Vector(1, 0, 0);
}

function HN_ProjectWorld(viewer, worldPos)
{
	if (!HN_IsValidPlayer(viewer)) return null;

	local eye = HN_EyePos(viewer);
	local ang = HN_EyeAngles(viewer);
	if (ang == null) return null;

	local forward = null;
	try { forward = ang.Forward(); } catch (e) {}
	if (forward == null) return null;

	local right = null;
	try { right = ang.Left() * -1.0; } catch (e) {}
	if (right == null)
	{
		right = HN_Normalize(HN_Cross(forward, Vector(0, 0, 1)));
		if (HN_LengthSq(right) < 0.00001) right = Vector(1, 0, 0);
	}

	local up = null;
	try { up = ang.Up(); } catch (e) {}
	if (up == null)
	{
		up = HN_Normalize(HN_Cross(right, forward));
		if (HN_LengthSq(up) < 0.00001) up = Vector(0, 0, 1);
	}

	local to = worldPos - eye;
	local z = HN_Dot(to, forward);
	if (z <= 1.0) return null;

	local xCam = HN_Dot(to, right);
	local yCam = HN_Dot(to, up);

	local tanX = tan((HN_FOV_X * HN_DEG2RAD) * 0.5);
	local tanY = tan((HN_FOV_Y * HN_DEG2RAD) * 0.5);
	if (tanX == 0.0 || tanY == 0.0) return null;

	local nx = xCam / (z * tanX);
	local ny = yCam / (z * tanY);

	// Fora do campo de visão: não renderiza.
	local lim = HN_Clamp(HN_VIEW_NORM_LIMIT, 0.5, 1.0);
	if (nx < -lim || nx > lim || ny < -lim || ny > lim) return null;

	// Corrige direção horizontal na projeção.
	local sx = 0.5 - (nx * 0.5);
	local sy = 0.5 - (ny * 0.5);

	return {
		x = HN_Clamp(sx, HN_MIN_X, HN_MAX_X),
		y = HN_Clamp(sy, HN_MIN_Y, HN_MAX_Y)
	};
}

function HN_StoreTracePos(attacker)
{
	if (!HN_IsValidPlayer(attacker)) return;

	local start = HN_EyePos(attacker);
	local endPos = start + (HN_Forward(attacker) * 8192.0);
	local tr = {
		start = start,
		end = endPos,
		ignore = attacker
	};
	if ("MASK_SHOT" in getroottable()) tr.mask <- MASK_SHOT;

	TraceLine(tr);
	local pos = ("pos" in tr) ? tr.pos : endPos;
	HN_LastHitPos[HN_GetUserKey(attacker)] <- pos;
}

function HN_InitSlots()
{
	if (HN_Slots.len() > 0) return;
	// Slots principais do Scripted HUD (mais compatíveis com flags como BLINK/TEXT).
	HN_Slots.append(HN_GetRootInt("HUD_LEFT_TOP", 0));
	HN_Slots.append(HN_GetRootInt("HUD_LEFT_BOT", 1));
	HN_Slots.append(HN_GetRootInt("HUD_MID_TOP", 2));
	HN_Slots.append(HN_GetRootInt("HUD_MID_BOT", 3));
}

function HN_InitHUD()
{
	if (HN_HudReady) return true;

	if (!("HUDSetLayout" in getroottable()) || !("HUDPlace" in getroottable()))
	{
		HN_Log("HUDSetLayout/HUDPlace unavailable (not in scripted mode?)");
		return false;
	}

	HN_InitSlots();

	local alignCenter = HN_GetRootInt("HUD_FLAG_ALIGN_CENTER", 0);
	local noBg = HN_GetRootInt("HUD_FLAG_NOBG", 0);
	local survivorsOnly = HN_GetRootInt("HUD_FLAG_TEAM_SURVIVORS", 0);
	HN_HideFlag = HN_GetRootInt("HUD_FLAG_NOTVISIBLE", 0);
	HN_BlinkFlag = HN_GetRootInt("HUD_FLAG_BLINK", 0);
	HN_TextFlag = HN_GetRootInt("HUD_FLAG_TEXT", 8192);
	HN_BaseFlags = HN_TextFlag | alignCenter | noBg | survivorsOnly;

	HN_HUDTable = { Fields = {} };
	HN_Floaters.clear();
	HN_FieldNames.clear();

	for (local i = 0; i < HN_MAX_FLOATERS; i++)
	{
		local name = "hn_float_" + i;
		HN_FieldNames.append(name);

		HN_Floaters.append({
			active = false,
			text = "",
			color = HN_COLOR_NORMAL,
			hs = false,
			x = HN_BASE_X,
			y0 = HN_BASE_Y,
			start = 0.0,
			life = HN_LIFE,
			useWorld = false,
			worldPos = Vector(0, 0, 0),
			anchor = null,
			anchorOff = Vector(0, 0, 0),
			viewer = null,
			biasX = 0.0,
			biasY = 0.0
		});

		HN_HUDTable.Fields[name] <- {
			slot = HN_Slots[i],
			dataval = "",
			flags = HN_BaseFlags | HN_HideFlag,
			color = HN_COLOR_NORMAL,
			fgcolor = HN_COLOR_NORMAL,
			name = name
		};

		HUDPlace(HN_Slots[i], HN_BASE_X, HN_BASE_Y + (i * 0.001), HN_WIDTH, HN_HEIGHT);
	}

	HUDSetLayout(HN_HUDTable);
	HN_HudReady = true;
	HN_Log("scripted HUD initialized");
	return true;
}

function HN_FindSlot()
{
	local now = HN_Now();
	local oldestIndex = 0;
	local oldestTime = now;

	for (local i = 0; i < HN_Floaters.len(); i++)
	{
		local f = HN_Floaters[i];
		if (!f.active) return i;
		if (f.start <= oldestTime)
		{
			oldestTime = f.start;
			oldestIndex = i;
		}
	}

	return oldestIndex;
}

function HN_ApplyField(idx, visible, x, y, text, color = HN_COLOR_NORMAL, extraFlags = 0)
{
	local name = HN_FieldNames[idx];
	local field = HN_HUDTable.Fields[name];

	if (visible)
	{
		field.dataval = text;
		field.flags = HN_BaseFlags | extraFlags;
		field.color = color;
		field.fgcolor = color;
		HUDPlace(HN_Slots[idx], x, y, HN_WIDTH, HN_HEIGHT);
	}
	else
	{
		field.dataval = "";
		field.flags = HN_BaseFlags | HN_HideFlag;
		field.color = HN_COLOR_NORMAL;
		field.fgcolor = HN_COLOR_NORMAL;
	}

	HN_HUDTable.Fields[name] = field;
}

function HN_UpdateHUDFrame()
{
	if (!HN_HudReady) return false;

	local now = HN_Now();
	local anyActive = false;

	for (local i = 0; i < HN_Floaters.len(); i++)
	{
		local f = HN_Floaters[i];
		if (!f.active)
		{
			HN_ApplyField(i, false, 0.0, 0.0, "");
			continue;
		}

		local t = (now - f.start) / f.life;
		if (t >= 1.0)
		{
			f.active = false;
			HN_Floaters[i] = f;
			HN_ApplyField(i, false, 0.0, 0.0, "");
			continue;
		}

		local baseX = f.x;
		local baseY = f.y0;

		if (f.useWorld)
		{
			local w = f.worldPos;
			if (f.anchor != null && f.anchor.IsValid())
			{
				w = f.anchor.GetOrigin() + f.anchorOff;
			}

			local viewer = f.viewer;
			if (!HN_IsValidPlayer(viewer))
			{
				try { viewer = GetListenServerHost(); } catch (e) {}
			}

			local screen = HN_ProjectWorld(viewer, w);
			if (screen == null)
			{
				// Se saiu da tela, some com o número.
				f.active = false;
				HN_Floaters[i] = f;
				HN_ApplyField(i, false, 0.0, 0.0, "");
				continue;
			}

			baseX = screen.x;
			baseY = screen.y;
			// Mantém o "puxão para o centro" fixo, mas com seguimento real no movimento.
			baseX = HN_Clamp(baseX + f.biasX, HN_MIN_X, HN_MAX_X);
			baseY = HN_Clamp(baseY + f.biasY, HN_MIN_Y, HN_MAX_Y);
			f.x = baseX;
			f.y0 = baseY;
		}

		anyActive = true;
		local y = baseY - (HN_RISE * t);
		local extraFlags = 0;
		if (HN_FORCE_BLINK_ALL) extraFlags = HN_BlinkFlag;
		else if (f.hs && HN_HS_BLINK) extraFlags = HN_BlinkFlag;
		HN_ApplyField(i, true, baseX, y, f.text, f.color, extraFlags);
		HN_Floaters[i] = f;
	}

	HUDSetLayout(HN_HUDTable);
	return anyActive;
}

function HN_ScheduleNextThink()
{
	// Prioriza função exportada no root (mais confiável para RunScriptCode).
	local code = "if(\"HN_RunThink\" in getroottable()) HN_RunThink(); else if(\"g_ModeScript\" in getroottable() && g_ModeScript != null && \"HN_RunThink\" in g_ModeScript) g_ModeScript.HN_RunThink();";
	DoEntFire("worldspawn", "RunScriptCode", code, HN_TICK, null, null);
}

function HN_RunThink()
{
	if (!HN_ThinkRunning) return;

	local keep = HN_UpdateHUDFrame();
	HN_ThinkRunning = keep;

	if (keep) HN_ScheduleNextThink();
}

function HN_PushDamageAt(dmg, attacker, worldPos = null, anchor = null, isHeadshot = false)
{
	if (!HN_ENABLED) return;
	if (dmg <= 0) return;

	if (!HN_InitHUD())
	{
		HN_ShowCenter(dmg.tostring());
		return;
	}

	local idx = HN_FindSlot();
	local now = HN_Now();
	local side = (idx % 2 == 0) ? -1.0 : 1.0;
	local x = HN_BASE_X + (HN_SPREAD * side);
	local y = HN_BASE_Y + (0.01 * idx);
	local useWorld = false;
	local biasX = 0.0;
	local biasY = 0.0;

	local trackWorld = (HN_FOLLOW_HIT && worldPos != null && HN_IsValidPlayer(attacker));
	if (trackWorld)
	{
		useWorld = true; // sempre acompanha/valida no update (evita número "solto" estático)
		local screen = HN_ProjectWorld(attacker, worldPos);
		if (screen != null)
		{
			local rawX = screen.x;
			local rawY = screen.y;
			local b = HN_Clamp(HN_AIM_BLEND, 0.0, 1.0);
			x = 0.5 + ((rawX - 0.5) * b) + HN_AIM_OFFSET_X;
			y = 0.5 + ((rawY - 0.5) * b) + HN_AIM_OFFSET_Y;
			x = HN_Clamp(x, HN_MIN_X, HN_MAX_X);
			y = HN_Clamp(y, HN_MIN_Y, HN_MAX_Y);
			biasX = x - rawX;
			biasY = y - rawY;
		}
	}

	local f = HN_Floaters[idx];
	f.active = true;
	f.hs = isHeadshot;
	f.text = dmg.tostring();
	f.color = isHeadshot ? HN_COLOR_HEADSHOT : HN_COLOR_NORMAL;
	f.x = x;
	f.y0 = y;
	f.start = now;
	f.life = HN_LIFE;
	f.useWorld = useWorld;
	f.worldPos = (worldPos != null) ? worldPos : Vector(0, 0, 0);
	f.anchor = anchor;
	f.anchorOff = Vector(0, 0, 0);
	f.viewer = attacker;
	f.biasX = biasX;
	f.biasY = biasY;

	if (useWorld && anchor != null && anchor.IsValid())
	{
		f.anchorOff = worldPos - anchor.GetOrigin();
	}

	HN_Floaters[idx] = f;

	if (!HN_ThinkRunning)
	{
		HN_ThinkRunning = true;
		HN_RunThink();
	}
}

function HN_ReadDamage(params)
{
	local dmg = 0;
	if ("dmg_health" in params) dmg = params.dmg_health;
	else if ("dmg_damage" in params) dmg = params.dmg_damage;
	else if ("damage" in params) dmg = params.damage;
	else if ("amount" in params) dmg = params.amount;
	return dmg;
}

function OnGameEvent_weapon_fire(params)
{
	if (!HN_ENABLED) return;
	if (!("userid" in params)) return;

	local attacker = GetPlayerFromUserID(params.userid);
	if (!HN_IsValidPlayer(attacker)) return;
	if (!HN_ShouldDisplay(attacker)) return;

	HN_StoreTracePos(attacker);
}

function OnGameEvent_player_hurt(params)
{
	if (!HN_ENABLED) return;
	if (!("attacker" in params)) return;

	local attacker = GetPlayerFromUserID(params.attacker);
	if (!HN_ShouldDisplay(attacker)) return;

	local dmg = HN_ReadDamage(params);
	local hitPos = null;
	local anchor = null;
	local center = null;

	local key = HN_GetUserKey(attacker);
	local trPos = null;
	if (key in HN_LastHitPos) trPos = HN_LastHitPos[key];

	if ("userid" in params)
	{
		local victim = GetPlayerFromUserID(params.userid);
		if (victim != null && victim.IsValid())
		{
			anchor = victim;
			local o = victim.GetOrigin();
			center = Vector(o.x, o.y, o.z + 55.0);
		}
	}

	if (center != null)
	{
		local maxSq = HN_TRACE_MAX_DIST * HN_TRACE_MAX_DIST;
		if (trPos != null && HN_LengthSq(trPos - center) <= maxSq) hitPos = trPos;
		else hitPos = center;
	}
	else if (trPos != null)
	{
		hitPos = trPos;
	}

	local hs = HN_IsHeadshot(params);
	HN_PushDamageAt(dmg, attacker, hitPos, anchor, hs);
}

function OnGameEvent_infected_hurt(params)
{
	if (!HN_ENABLED) return;
	if (!("attacker" in params)) return;

	local attacker = GetPlayerFromUserID(params.attacker);
	if (!HN_ShouldDisplay(attacker)) return;

	local dmg = HN_ReadDamage(params);
	local hitPos = null;
	local anchor = null;
	local center = null;

	local key = HN_GetUserKey(attacker);
	local trPos = null;
	if (key in HN_LastHitPos) trPos = HN_LastHitPos[key];

	if ("entityid" in params)
	{
		local infected = null;
		try { infected = EntIndexToHScript(params.entityid); } catch (e) {}
		if (infected != null && infected.IsValid())
		{
			anchor = infected;
			local o = infected.GetOrigin();
			center = Vector(o.x, o.y, o.z + 40.0);
		}
	}

	if (center != null)
	{
		local maxSq = HN_TRACE_MAX_DIST * HN_TRACE_MAX_DIST;
		if (trPos != null && HN_LengthSq(trPos - center) <= maxSq) hitPos = trPos;
		else hitPos = center;
	}
	else if (trPos != null)
	{
		hitPos = trPos;
	}

	if (hitPos == null)
	{
		local eye = HN_EyePos(attacker);
		hitPos = eye + (HN_Forward(attacker) * 64.0);
	}

	local hs = HN_IsHeadshot(params);
	HN_PushDamageAt(dmg, attacker, hitPos, anchor, hs);
}

function OnGameEvent_round_start(params)
{
	HN_LastHitPos.clear();
	HN_ThinkRunning = false;
	if (HN_HudReady && HN_Floaters.len() > 0)
	{
		for (local i = 0; i < HN_Floaters.len(); i++)
		{
			local f = HN_Floaters[i];
			f.active = false;
			HN_Floaters[i] = f;
			HN_ApplyField(i, false, 0.0, 0.0, "");
		}
		HUDSetLayout(HN_HUDTable);
	}
}

function HN_RegisterCallbacks()
{
	if (HN_EventsRegistered) return;

	if ("__CollectGameEventCallbacks" in getroottable())
	{
		__CollectGameEventCallbacks(this);
		HN_EventsRegistered = true;
		HN_Log("callbacks registered via __CollectGameEventCallbacks");
		return;
	}

	if ("RegisterScriptGameEventListener" in getroottable())
	{
		RegisterScriptGameEventListener("weapon_fire");
		RegisterScriptGameEventListener("player_hurt");
		RegisterScriptGameEventListener("infected_hurt");
		RegisterScriptGameEventListener("round_start");
		HN_EventsRegistered = true;
		HN_Log("callbacks registered via RegisterScriptGameEventListener");
	}
}

function HN_Test_Internal()
{
	local p = null;
	try { p = GetListenServerHost(); } catch (e) {}
	if (HN_IsValidPlayer(p))
	{
		local pos = HN_EyePos(p) + (HN_Forward(p) * 180.0);
		HN_PushDamageAt(99, p, pos, null);
	}
	else
	{
		HN_PushDamageAt(99, null, null, null);
	}
	HN_ShowCenter("99");
}

try { ::HN_Test <- HN_Test_Internal; } catch (e) {}
try { ::HN_RunThink <- HN_RunThink; } catch (e) {}
try
{
	if ("g_ModeScript" in getroottable() && g_ModeScript != null)
	{
		g_ModeScript.HN_Test <- HN_Test_Internal;
		g_ModeScript.HN_RunThink <- HN_RunThink;
	}
}
catch (e) {}

HN_RegisterCallbacks();
HN_Log("loaded");
