EWECharacterModels = {
    male = 'mp_m_freemode_01',
    female = 'mp_f_freemode_01',
}

-- Server-side numeric bounds. The editor gets actual ranges from the preview ped.
local defaults = Config.AppearanceDefaults
Config.Appearance = {}
local function field(key, label, group, kind, id, min, max)
    local f = {key = key, label = label, group = group, kind = kind, id = id, min = min, max = max, default = defaults[key]}
    table.insert(Config.Appearance, f)
    return f
end

field('father', 'Father', 'Heritage', 'parent', 0, 0, 255)
field('mother', 'Mother', 'Heritage', 'parent', 1, 0, 255)
field('blend', 'Resemblance', 'Heritage', 'blend', nil, 0, 100)
field('skin', 'Skin blend', 'Heritage', 'blend', nil, 0, 100)
field('eyes', 'Eye colour', 'Eyes & cheeks', 'palette', 'eyes', 0, 31)

local features = {
    {'nose', 'Nose width'}, {'noseHeight', 'Nose height'}, {'noseLength', 'Nose length'},
    {'noseBridge', 'Nose bridge'}, {'noseTip', 'Nose tip'}, {'noseTwist', 'Nose twist'},
    {'browHeight', 'Brow height'}, {'browDepth', 'Brow depth'}, {'cheekHeight', 'Cheekbone height'},
    {'cheekWidth', 'Cheekbone width'}, {'cheeks', 'Cheek fullness'}, {'eyeOpening', 'Eye opening'},
    {'lips', 'Lip thickness'}, {'jaw', 'Jaw width'}, {'jawShape', 'Jaw shape'}, {'chinHeight', 'Chin height'},
    {'chin', 'Chin length'}, {'chinWidth', 'Chin width'}, {'chinShape', 'Chin shape'}, {'neck', 'Neck thickness'}
}
for i, pair in ipairs(features) do
    local group = i <= 6 and 'Nose' or i <= 12 and 'Eyes & cheeks' or 'Jaw & chin'
    field(pair[1], pair[2], group, 'feature', i - 1, -100, 100)
end

local function wearable(key, label, group, id, prop)
    local f = field(key, label, group, prop and 'prop' or 'component', id, prop and -1 or 0, 65535)
    f.texture = key .. 'Texture'
end
wearable('hair', 'Hairstyle', 'Hair', 2)
field('colour', 'Hair colour', 'Hair', 'palette', 'hair', 0, 63)
field('highlight', 'Highlights', 'Hair', 'palette', 'hair', 0, 63)

local function overlay(key, label, group, id, palette)
    local f = field(key, label, group, 'overlay', id, -1, 254)
    f.opacity = key .. 'Opacity'
    if palette then
        f.colour = key .. 'Colour'
        f.tint = palette == 'hair' and 1 or 2
        field(f.colour, label .. ' colour', group, 'palette', palette, 0, 63).parent = key
    end
end
overlay('brows', 'Eyebrows', 'Brows & beard', 2, 'hair')
overlay('beard', 'Facial hair', 'Brows & beard', 1, 'hair')
overlay('makeup', 'Makeup', 'Cosmetics', 4, 'makeup')
overlay('blush', 'Blush', 'Cosmetics', 5, 'makeup')
overlay('lipstick', 'Lipstick', 'Cosmetics', 8, 'makeup')
overlay('blemishes', 'Blemishes', 'Skin', 0)
overlay('age', 'Ageing', 'Skin', 3)
overlay('complexion', 'Complexion', 'Skin', 6)
overlay('sun', 'Sun damage', 'Skin', 7)
overlay('moles', 'Moles & freckles', 'Skin', 9)
overlay('chest', 'Chest hair', 'Body', 10, 'hair')
overlay('bodyMarks', 'Body blemishes', 'Body', 11)
overlay('extraMarks', 'Additional blemishes', 'Body', 12)

wearable('top', 'Top', 'Upper body', 11)
wearable('arms', 'Arms & gloves', 'Upper body', 3)
wearable('shirt', 'Undershirt', 'Upper body', 8)
wearable('pants', 'Trousers', 'Lower body', 4)
wearable('shoes', 'Shoes', 'Lower body', 6)
wearable('mask', 'Mask', 'Headwear', 1)
wearable('hat', 'Hat', 'Headwear', 0, true)
wearable('glasses', 'Glasses', 'Headwear', 1, true)
wearable('ears', 'Earrings', 'Accessories', 2, true)
wearable('watch', 'Watch', 'Accessories', 6, true)
wearable('bracelet', 'Bracelet', 'Accessories', 7, true)
wearable('accessory', 'Neck accessories', 'Accessories', 7)
wearable('bag', 'Bag', 'Equipment', 5)
wearable('vest', 'Body armour', 'Equipment', 9)
wearable('decal', 'Decals', 'Equipment', 10)
