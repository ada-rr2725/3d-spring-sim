--!strict
-- Sound. Built on the modular Audio API (AudioPlayer -> Wire -> AudioEmitter), not on `Sound`:
-- `Sound`, `SoundGroup` and `SoundEffect` are discouraged now and get no acoustic simulation.
--
-- WHY THESE FIRE OFF PHYSICS, NOT OFF INPUT. A pump is an input event that only the rider's own
-- client knows about, so triggering the sound from the input would mean either a remote per bounce
-- or silence from everybody else's stick. Instead every client watches the SPRING on every pogo it
-- can see and fires on the spring's own behaviour -- a fast extension is a release, a fast
-- compression is a landing. Both are visible in the replicated physics, so the whole well is
-- audible with no network traffic at all, and the sound cannot ever disagree with what the stick
-- just did.
--
-- Hearing other people's sticks matters: the pitch is the game telling you where everyone is.

return {
	-- Roblox's own "Short spring sound" -- a first-party asset, so it cannot be moderated away
	-- from under the game the way a random upload can.
	springAsset = "rbxassetid://12222124",
	-- Pro Sound Effects' metal box impact, for a metal pad arriving on concrete. Its own catalogue
	-- description is "Metal Box, Hits, Bump, SECOND HAS CLANG", and it runs 2.17 seconds -- so every
	-- single landing played the thud and then, most of a second later, a ringing metallic clang.
	-- That stray clang was the "metal recoil" heard over the top of the pogo, and it was never a
	-- third sound effect at all: it was the tail of this one. See landClip.
	landAsset = "rbxassetid://9116524151",

	-- A SPRING MOVING IS NOT A SPRING FIRING. Rate of change of compression alone was far too easy
	-- to trip: a damping ratio of 0.4 means the spring is always ringing a little, and every settle,
	-- scuff and nudge of the pad crossed the old thresholds. The result was a boing and a metal
	-- clang on essentially any contact with the ground, at a volume that lurched about because the
	-- strength scaling was reading jitter.
	--
	-- So both sounds now need corroboration from the RIG'S OWN MOTION as well: a release has to
	-- actually be throwing him up the stick's axis, and a landing has to follow a real fall. Both
	-- are still read off replicated physics, so every stick in the well is still audible with no
	-- network traffic -- the test is simply no longer fooled by a spring twitching in place.

	-- ---- Release ----------------------------------------------------------------------------
	-- The payoff sound. Volume and pitch both scale with how hard the spring actually fired, so a
	-- weak tap is a quiet low twang and a fully charged, well-synced pump is a loud sharp one. That
	-- makes the sound a readout of your timing rather than decoration on it.
	--
	-- The ceiling used to be 1.5, i.e. deliberately clipping, which is where the volume spikes came
	-- from. Nothing here goes above 1 now.
	releaseVolume = { 0.22, 0.8 },
	-- Pitched DOWN from 0.85/1.25. Roblox's stock spring sample is small and tinny played straight,
	-- which is what made it read as a metallic twang rather than a pogo; slowed down it gains body
	-- and sounds like a big spring under load, which is the Happy Wheels pogo noise.
	releasePitch = { 0.72, 1.05 },
	-- Extension speed, in compression-units per second, that counts as the spring firing at all.
	releaseRate = 4.5,
	-- Extension speed treated as a full-power release.
	releaseRateMax = 14.0,
	-- The spring must have been at least this compressed for a release to be worth hearing. Raised
	-- from 0.18, which the spring passes through on every ordinary bounce.
	releaseMinCompression = 0.45,
	-- ...and the rig must actually be going somewhere, measured along the STICK'S own up axis so it
	-- counts whatever angle he fires at. A real release puts tens of studs per second into the rig;
	-- a spring settling in place puts in nothing.
	releaseMinRise = 16,

	-- ---- Landing ----------------------------------------------------------------------------
	-- The metal pad arriving. Much quieter than it was: this fires on every touchdown, so it is
	-- punctuation, not an event.
	landVolume = { 0.08, 0.34 },
	landPitch = { 0.8, 1.15 },
	landRate = 5.0,
	landRateMax = 16.0,
	-- Seconds of the landing sample actually played. The sample's first quarter-second is the impact
	-- and everything after it is decay and that stray clang, so the player is clipped to the
	-- transient. Cheaper and more reliable than hunting for a cleaner asset, and it keeps a
	-- first-party sound that cannot be moderated out from under the game.
	landClip = 0.26,
	-- And only after a genuine fall. Below this he has merely settled onto the pad, which should be
	-- silent -- it was the main source of clanging while standing about doing nothing.
	landMinFall = 20,

	-- One sound per stick per window, or a spring that chatters across the trigger fires dozens of
	-- times in a second and turns into a buzz.
	debounce = 0.22,

	-- ---- Damage -----------------------------------------------------------------------------
	-- ROBLOXIFIED, which here means DRY. The reference's crush is a wet gore sound, and the
	-- catalogue has plenty of those -- head explodes, gushy impacts, splatter. All of them were
	-- passed over deliberately: the brief is Happy Wheels' comedy of destruction with the gore
	-- taken out, so the weight has to come from a big hollow CRACK and a hard snap rather than
	-- from anything that sounds like a body.
	--
	-- Both are first-party Pro Sound Effects assets, for the same reason the spring is: a
	-- first-party sound cannot be moderated away from under a live game the way an upload can.

	-- Giant PVC pipe struck hard. Pitched well down and clipped to the transient it is a huge dull
	-- crack -- the sound of something structural failing, with no splat in it.
	-- WHY THIS CHANGED. The old pairing sounded like a laser beam, and the cause was the PITCH,
	-- not the sample: it played at 0.48-0.62 speed, and dropping a short impact that far turns its
	-- tail into a descending synthetic sweep. Everything here now runs near 1.0.
	--
	-- Two layers, because one sound cannot be both the joke and the violence:
	--   the BONE CRACK is what makes it land as a crushing
	--   the OOF over the top is the Roblox-native punchline, instantly readable as "he just died"
	--
	-- Bone Cracks 24 is first-party ProSoundEffects, described as dry, crackly and grainy, and is
	-- preferred over the wetter gore samples in the same set for the reason given above: dry reads
	-- as impact, wet reads as gore, and this game is deliberately not gory.
	crushAsset = "rbxassetid://9113544221",
	crushVolume = { 0.5, 1.0 },
	-- Barely under normal, so a square hit sounds heavier without becoming a sweep.
	crushPitch = { 1.0, 0.86 },
	crushClip = 1.0,

	-- The oof, layered on top of the crack at the same position so the two arrive as one event.
	-- 0.45 seconds, so it is a stab rather than a wail.
	oofAsset = "rbxassetid://2926059729",
	oofVolume = { 0.55, 0.95 },
	oofPitch = { 1.0, 0.88 },
	oofClip = 0.45,
	-- Seconds after a crush during which individual limb snaps stay quiet, so the crack and the
	-- oof are the sound of it rather than competing with a dozen smaller ones.
	crushSnapSilence = 0.4,

	-- A bone going. Same family, pitched UP and clipped much shorter, so a limb coming off is a
	-- sharp snap against the crush's low boom rather than a smaller copy of it.
	snapAsset = "rbxassetid://9114581191",
	snapVolume = { 0.3, 0.55 },
	snapPitch = { 1.45, 1.15 },
	snapClip = 0.2,

	-- How far a crush carries. Much further than the pogo: being able to hear someone else get
	-- flattened across the well is the emotional payload of the whole core loop, so it is the one
	-- sound in the game that is deliberately audible from anywhere in the arena.
	crushDistance = 190,

	-- ---- 3D ---------------------------------------------------------------------------------
	-- Heard clearly across the well, gone well before the far wall. The well is 18 columns at 6
	-- studs, so 108 studs wide: audible at about half that keeps your own stick dominant while
	-- still placing everyone else's.
	audibleDistance = 55,
	rolloffStart = 12,
}
