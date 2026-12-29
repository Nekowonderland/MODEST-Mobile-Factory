-- DIMENSIONAL RADAR CONFIGURATION --
-- Shared by the data stage (prototypes/entity/dimensional-radar.lua) and the control stage (RDR). --
-- Distances in chunks (32 tiles), index 1 = without range research, 2-4 = MFRadarRange-1..3 --
_mfRadar = {
	range = {14, 20, 26, 32},      -- radius that is explored around the Mobile Factory
	speed = {0.5, 1, 2, 4},        -- explored chunks per second
	liveRadius = {3, 4, 5, 6},     -- always visible around the Mobile Factory (square)
	liveSeconds = 5,               -- seconds between two refreshes of the visible area
	rescanMinutes = 10,            -- a finished exploration looks for new chunks again after this time
	-- Deep Scan: chosen area on the map --
	deepRange = 64,                -- maximal distance
	deepSize = 15,                 -- maximal edge length of one area
	deepQueue = 450,               -- chunks waiting at most
	deepPerSecond = 8,
	-- Resource Scan --
	surveyPerUpdate = 3,           -- chunks counted per update (4 updates per second)
	surveyLiveSeconds = 120,       -- the visible area is counted again after this time
	-- Quatron, all divided by purity ^ costPower (like the Access Points) --
	liveCost = 2,                  -- per second
	liveCostPerChunk = 0.05,       -- per second and visible chunk
	exploreCost = 20,              -- per explored chunk
	deepCost = 40,                 -- per chunk, x (1 + distance / deepDistance)
	deepDistance = 20,
	costPower = 0.7,
	energyUsage = "1MW",
}
