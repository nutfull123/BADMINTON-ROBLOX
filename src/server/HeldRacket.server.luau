--!strict
-- Starts HeldRacket on server boot so every player holds their main racket in town.
local HeldRacket = require(script.Parent:WaitForChild("HeldRacket")) :: any
HeldRacket.start()
