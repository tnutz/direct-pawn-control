"""Writes hand-test-180-split.json and hand-test-180-solo.json (the hand tests before DPC 0.9.180 / Split 0.2.2)."""
import json, os
HERE = os.path.dirname(os.path.abspath(__file__))
S = "local S=require('DirectPawnControl/shared'); local R=S.R; "
P = {
 "ver": "local A=_G.DPC_API; local V=_G.DPC_SplitScreen; return (A and A.dpc_version or 'no API')..' / split '..tostring(V and V.version)",
 "who": S + "local c=R.cp; if not (c and c.on) then return 'co-op off, '..(S.state.active and 'on a pawn' or 'on the Arisen') end; local function n(x) return x=='arisen' and 'Arisen' or ('pawn '..tostring(x)) end; local k=0; for _ in pairs(R.players()) do k=k+1 end; return k..' players: P1 '..n(c.char[1])..', P2 '..n(c.char[2])..(c.ar2 and ', Arisen on another player' or '')",
 "split": "local V=_G.DPC_SplitScreen; return V and V.active==true",
 "sp_grab": S + "return R.sp.n.struggle + R.sp.n.escape",
 "sp_air": S + "return R.sp.n.bend > 0 and R.sp.n.air or 0",
 "sp_throw": S + "return R.sp.n.throw",
 "sp_seat": S + "return R.sp.n.cancel",
 "sp_counter": S + "return R.sp.n.counter",
 "sp_err": S + "return R.sp.err",
 "orders": S + "local l=R.dord_last; return tostring(R.dord_n or 0)..' orders, last '..(l and (tostring(l.who)..' '..l.name) or '-')",
 "order_n": S + "return R.dord_n or 0",
 "ai": S + "local b=S.brain; if not (b and b.def and b.aim) then return 'NOT LOADED: press Reset Scripts' end; return 'loaded, aimed frames '..b.aim.n..', attacks seen '..b.def.hits..', guards '..b.def.guards..', dodges '..b.def.dodges..', stepped out '..b.def.escapes",
 "ai_aim": S + "local b=S.brain; return b and b.aim and b.aim.n or -1",
 "ai_err": S + "local b=S.brain; return b and b.aim and b.def and (b.aim.err + b.def.err) or -1",
}
def w(text, cmds=None, expect=None):
    s = {"wait": True, "text": text}
    if cmds: s["cmds"] = cmds
    if expect: s["expect"] = expect
    return s
def gt(probe, label): return {"probe": probe, "agg": "max", "op": ">", "value": 0, "label": label}
def spawn(enemy, n, dist): return [{"cmd": "despawn"}, {"cmd": "spawn", "enemy": enemy, "count": n, "dist": dist, "angle": 0, "still": False, "tough": True}]
OGRE, GOBLINS, WOLVES, CLEAR = spawn(8, 1, 22), spawn(1, 3, 18), spawn(4, 3, 20), [{"cmd": "despawn"}]
ODD = " Something wrong? Press Home right then, it saves the last 30 seconds."

def plan(pid, title, intro, steps, show, probes):
    n = len(steps)
    for i, s in enumerate(steps): s["text"] = "%d/%d %s" % (i + 1, n, s["text"])
    d = {"id": pid, "title": title, "intro": intro, "requires": {"DirectPawnControl": "0.9.180", "TestGuide": "2.7"},
         "record": {"hz": 5, "out": "test_guide/result_%s.json" % pid, "show": show, "probes": {k: P[k] for k in probes}}, "steps": steps}
    with open(os.path.join(HERE, pid + ".json"), "w", encoding="utf-8", newline="\n") as f: json.dump(d, f, indent=1)

plan("hand-test-180-split", "Hand test 1 of 2: split screen, 2 then 3 players",
 "About 15 min in a quiet open place outside town, split screen on. Test monsters appear at some steps and can't die." + ODD,
 [w("SETUP. Two players in split screen: player 1 on the Archer, player 2 on the Arisen (hold L1 + click L3 for the next character). Check 'who'. End: an ogre appears about 22 m ahead.",
    expect=[{"probe": "split", "agg": "last", "label": "split screen is on"}]),
  w("BOWS. Player 1's Archer and player 2's Magick Archer: hold R1 and look around, shoot, then use skills while aiming. Does each body face its OWN view, and do shots go where that view points? End.", OGRE),
  w("SPELLS AND MELEE. Player 1 takes the Mage: chant, aim and cast. Then the Fighter: light, heavy, skills. Do spells and hits go at what player 1 looks at? End.", OGRE),
  w("PLAYER 1'S BUTTON GUIDE (two players). Player 1: press a key, then a controller button, back and forth a few times, also while holding the skill button. Do the lines stay in their corner without overlapping? End.", CLEAR),
  w("PLAYER 3 JOINS (hold L3 + R3 on the third controller) and takes the Mage. No third controller? Press End through steps 5 to 8. End.", CLEAR),
  w("PLAYER 3 CASTS. Chant a spell, and push the left stick sideways during the chant and while casting. The Mage should keep facing player 3's view and strafe, not turn to the stick. End.", OGRE),
  w("PLAYER 3 AIMS. Player 2 moves off the Arisen, player 3 takes him. Hold R1, look around, shoot. Does he face and shoot where player 3's view points? End.", OGRE),
  w("PLAYER 3'S ORDERS, still on the Arisen. Next to a pawn, hold D-pad down: high five. Then tap D-pad up (Go), down (To me), left (Help) and right (Wait). Do the pawns react each time? End.", CLEAR,
    [gt("order_n", "orders were counted")]),
  w("DONE. The monsters are gone. Tell Claude the step numbers that looked wrong, then End. Next: hand test 2, one player.", CLEAR)],
 ["ver", "who", "orders"], ["ver", "who", "split", "orders", "order_n"])

plan("hand-test-180-solo", "Hand test 2 of 2: playing a pawn alone, and the AI Arisen",
 "About 12 min, one player, outside town. FIRST end co-op, then press Reset Scripts in the REFramework menu: it loads the new AI Arisen. Then End." + ODD,
 [w("SETUP. Co-op off. Take control of the Fighter. 'ai' must say loaded. End: three goblins that can't die appear.",
    expect=[{"probe": "ai_err", "agg": "last", "op": "==", "value": 0, "label": "the new AI Arisen is loaded, no errors"}]),
  w("JUMP ATTACKS. On the Fighter: jump, then attack while you hold the stick, light and heavy. The drift is small. Does it feel like the Arisen's, with no sudden slide? End.", GOBLINS, [gt("sp_air", "air steering ran")]),
  w("GRABS. Let the ogre catch your Fighter, then mash attack or push the left stick. Do you break free like the Arisen would? If it won't grab you, End.", OGRE, [gt("sp_grab", "mashing counted")]),
  w("THE AI ARISEN AIMS. Stay on the Fighter and leave the wolves to him. Does he aim his bow skills, and do they hit wolves that run? Watch for a minute. End.", WOLVES, [gt("ai_aim", "he aimed")]),
  w("THE AI ARISEN AVOIDS HITS. Let the ogre go for him. A Magick Archer should step out of an attack. Guarding is for a Fighter Arisen and dodging for a Thief, so you won't see those now. Does he get away in time? End.", OGRE,
    [{"probe": "ai_err", "agg": "last", "op": "==", "value": 0, "label": "no errors"}]),
  w("THROWING. Still on the Fighter: pick up a rock, barrel or pot. Throw it without aiming: it should go straight ahead. Then one while aiming: it should go where you look. End.", CLEAR, [gt("sp_throw", "a throw was handled")]),
  w("SEATS. Only if one is near: sit on a bench as the pawn, or turn a crank, then press the cancel button. Does the pawn get off? Nothing near: End.", CLEAR),
  w("WARRIOR COUNTER. Only if a Warrior is in the party: play the Warrior and time the counter. Does it work by your timing, not by luck? No Warrior: End.", GOBLINS),
  w("DONE. The monsters are gone. Tell Claude the step numbers that looked wrong, then End.", CLEAR,
    [{"probe": "sp_err", "agg": "last", "op": "==", "value": 0, "label": "no errors in the pawn fixes"}])],
 ["who", "ai"], ["ver", "who", "ai", "ai_aim", "ai_err", "sp_air", "sp_grab", "sp_throw", "sp_seat", "sp_counter", "sp_err"])
