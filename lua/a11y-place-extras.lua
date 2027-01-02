-- Optional destinations inside a game subregion. Use a stable id, a BG3Access
-- localization handle and a checked point in world coordinates (X, height, Z).
-- The entrance is the near-side entity of a known passage, when available.
return {
    WLD_Main_A={
        -- https://bg3.wiki/wiki/Overgrown_Ruins#Refectory
        -- The game's surface at the centre of the antechamber is 20.324 m.
        {id="refectory-antechamber",parent="CHA_UpperFloor_SUB",
            handle="BG3AccessRefectoryAntechamber",point={-173.5,20.324,-322},
            entrance="2647dac6-234b-4e6f-8321-f88e95359fc4"},
    },
}
