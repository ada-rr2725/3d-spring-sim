--!strict
-- How compressed a pogo spring is, 0 = fully extended, 1 = fully compressed.
--
-- Measured against the spring's CONFIGURED free and minimum lengths, not its live FreeLength,
-- which the charge winds up and down. So this answers "how far is the rod up the tube", which is
-- what the slot in the tube shows the player -- and stays a stable readout while the charge is
-- moving the spring's own rest point around underneath it.

local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").Config)

local P = Config.Pogo

local SpringRead = {}

function SpringRead.compression(socket: Attachment, head: Attachment): number
	local length = (socket.WorldPosition - head.WorldPosition).Magnitude
	local span = P.spring.freeLength - P.spring.minLength
	if span <= 0 then
		return 0
	end
	return math.clamp((P.spring.freeLength - length) / span, 0, 1)
end

return SpringRead
