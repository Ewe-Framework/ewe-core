-- DO NOT REMOVE
Config = Config or {}

-- Appearance Settings
Config.AppearanceDefaults = {
    -- Heritage
    -- Use parent IDs for father and mother. Resemblance and skin blend range from 0 to 100.
    father = 4,           -- Father
    mother = 25,          -- Mother
    blend = 50,           -- Resemblance
    skin = 50,            -- Skin blend

    -- Eye Colour
    -- Eye colour ranges from 0 to 31.
    eyes = 2,             -- Eye colour

    -- Nose
    -- All face sliders range from -100 to 100. Use 0 for a neutral setting.
    nose = 0,             -- Nose width
    noseHeight = 0,       -- Nose height
    noseLength = 0,       -- Nose length
    noseBridge = 0,       -- Nose bridge
    noseTip = 0,          -- Nose tip
    noseTwist = 0,        -- Nose twist

    -- Eyes & Cheeks
    browHeight = 0,       -- Brow height
    browDepth = 0,        -- Brow depth
    cheekHeight = 0,      -- Cheekbone height
    cheekWidth = 0,       -- Cheekbone width
    cheeks = 0,           -- Cheek fullness
    eyeOpening = 0,       -- Eye opening

    -- Jaw & Chin
    lips = 0,             -- Lip thickness
    jaw = 0,              -- Jaw width
    jawShape = 0,         -- Jaw shape
    chinHeight = 0,       -- Chin height
    chin = 0,             -- Chin length
    chinWidth = 0,        -- Chin width
    chinShape = 0,        -- Chin shape
    neck = 0,             -- Neck thickness

    -- Hair
    -- Use a hairstyle number and colour IDs from 0 to 63.
    hair = 3,             -- Hairstyle
    colour = 2,           -- Hair colour
    highlight = 1,        -- Highlights

    -- Brows & Beard
    -- For face and body overlays, -1 hides the style. Colour IDs range from 0 to 63.
    brows = 2,            -- Eyebrows
    browsColour = 2,      -- Eyebrows colour
    beard = -1,           -- Facial hair
    beardColour = 2,      -- Facial hair colour

    -- Cosmetics
    makeup = -1,          -- Makeup
    makeupColour = 2,     -- Makeup colour
    blush = -1,           -- Blush
    blushColour = 2,      -- Blush colour
    lipstick = -1,        -- Lipstick
    lipstickColour = 2,   -- Lipstick colour

    -- Skin
    blemishes = -1,       -- Blemishes
    age = -1,             -- Ageing
    complexion = -1,      -- Complexion
    sun = -1,             -- Sun damage
    moles = -1,           -- Moles & freckles

    -- Body
    chest = -1,           -- Chest hair
    chestColour = 2,      -- Chest hair colour
    bodyMarks = -1,       -- Body blemishes
    extraMarks = -1,      -- Additional blemishes

    -- Upper Body
    -- Use clothing style numbers starting at 0. The first texture is used by default.
    top = 0,              -- Top
    arms = 0,             -- Arms & gloves
    shirt = 15,           -- Undershirt

    -- Lower Body
    pants = 1,            -- Trousers
    shoes = 1,            -- Shoes

    -- Headwear
    -- Use -1 to remove hats, glasses, earrings, watches or bracelets.
    mask = 0,             -- Mask
    hat = -1,             -- Hat
    glasses = -1,         -- Glasses

    -- Accessories
    ears = -1,            -- Earrings
    watch = -1,           -- Watch
    bracelet = -1,        -- Bracelet
    accessory = 0,        -- Neck accessories

    -- Equipment
    bag = 0,              -- Bag
    vest = 0,             -- Body armour
    decal = 0,            -- Decals
}
