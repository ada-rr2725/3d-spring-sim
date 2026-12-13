--!strict
-- Visual identity: a grimy arcade service-shaft. Dark steel well, hazard-striped rim, pieces in
-- saturated arcade colours with a little emission so they read as the threat even in shadow.

return {
	wellShell = { color = Color3.fromRGB(38, 42, 52), material = Enum.Material.Metal },
	wellFloor = { color = Color3.fromRGB(26, 29, 36), material = Enum.Material.DiamondPlate },
	wellRim = { color = Color3.fromRGB(221, 171, 46), material = Enum.Material.Metal },
	lobbyFloor = { color = Color3.fromRGB(44, 48, 58), material = Enum.Material.DiamondPlate },
	lobbyAccent = { color = Color3.fromRGB(221, 171, 46), material = Enum.Material.Neon },

	-- Classic tetromino palette, kept distinguishable at small size on a phone.
	pieceColors = {
		I = Color3.fromRGB(52, 201, 235),
		O = Color3.fromRGB(240, 200, 48),
		T = Color3.fromRGB(168, 86, 214),
		S = Color3.fromRGB(86, 204, 96),
		Z = Color3.fromRGB(228, 70, 70),
		J = Color3.fromRGB(66, 110, 225),
		L = Color3.fromRGB(235, 142, 46),
	},
	pieceMaterial = Enum.Material.SmoothPlastic,
	-- Falling pieces glow slightly; settled ones go inert, so the live threat is obvious.
	fallingTransparency = 0,
	settledDarken = 0.42,

	ghostColor = Color3.fromRGB(255, 255, 255),
	ghostTransparency = 0.72,

	pogo = {
		shaft = { color = Color3.fromRGB(196, 199, 206), material = Enum.Material.Metal },
		grip = { color = Color3.fromRGB(32, 34, 40), material = Enum.Material.SmoothPlastic },
		piston = { color = Color3.fromRGB(142, 146, 155), material = Enum.Material.Metal },
		spring = { color = Color3.fromRGB(221, 171, 46), material = Enum.Material.Metal },
	},

	lighting = {
		ambient = Color3.fromRGB(70, 74, 86),
		outdoorAmbient = Color3.fromRGB(88, 92, 104),
		brightness = 2.1,
		clockTime = 15.2,
		fogColor = Color3.fromRGB(28, 31, 38),
		fogEnd = 900,
		exposure = 0.08,
	},
}
