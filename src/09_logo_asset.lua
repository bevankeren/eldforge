-- Original user-supplied logo. No Roblox asset upload or personal Downloads path required.
do
    local branding = {
        asset = "assets/fluffy-logo.png",
        url = "https://raw.githubusercontent.com/bevankeren/eldforge/main/assets/fluffy-logo.png",
        cache = "BeverlyHub/Eldforge/assets/fluffy-logo-bdfc4474ae1a.png",
        sha256 = "bdfc4474ae1a0367b00fec2e969ae5d9440b6f6babcfd6b89c630bd634b02e44",
        bytes = 1218431,
        state = "UNRESOLVED",
    }
    -- Keep the exact original image, including its pink color and dark background.
    EldforgeHub.Branding = branding

    local function validLogo(data)
        return type(data) == "string" and #data == branding.bytes
            and data:sub(1, 8) == "\137PNG\r\n\26\n"
    end

    function EldforgeHub.resolveBrandLogo()
        if branding.image then return branding.image end
        local register = getcustomasset or getsynasset
        if type(register) ~= "function" then
            branding.state = "UNSUPPORTED_CUSTOM_ASSETS"
            return nil
        end
        local function loadFile(path)
            if type(isfile) ~= "function" then return nil end
            local ok, exists = pcall(isfile, path)
            if not ok or not exists then return nil end
            if type(readfile) == "function" then
                local readOK, data = pcall(readfile, path)
                if not readOK or not validLogo(data) then return nil end
            end
            local registered, image = pcall(register, path)
            if registered and type(image) == "string" and image ~= "" then
                branding.image, branding.state = image, "READY"
                branding.lastError = nil
                return image
            end
            return nil
        end
        for _, path in ipairs({ branding.cache, branding.asset, "eldforge/" .. branding.asset }) do
            local image = loadFile(path)
            if image then return image end
        end
        if type(writefile) ~= "function" or type(makefolder) ~= "function" then
            branding.state = "MISSING_ASSET_FILESYSTEM"
            return nil
        end
        local ok, result = pcall(function()
            local data = game:HttpGet(branding.url)
            assert(validLogo(data), "Logo download did not return the original PNG")
            for _, folder in ipairs({ "BeverlyHub", "BeverlyHub/Eldforge", "BeverlyHub/Eldforge/assets" }) do
                if type(isfolder) ~= "function" or not isfolder(folder) then makefolder(folder) end
            end
            writefile(branding.cache, data)
            return loadFile(branding.cache)
        end)
        if ok and result then return result end
        branding.state = "UNAVAILABLE"
        branding.lastError = ok and "Asset registration unavailable" or tostring(result)
        return nil -- Leave the library's default icon intact if an executor cannot load images.
    end

    function EldforgeHub.styleBrandLogoImages(image)
        local library = EldforgeHub.Library
        local gui = library and library.ScreenGui
        if not image or not gui then return end
        for _, object in ipairs(gui:GetDescendants()) do
            if (object:IsA("ImageLabel") or object:IsA("ImageButton")) and object.Image == image then
                -- The menu icon is normally theme-tinted; this artwork must remain pink.
                local registry = library.Registry and library.Registry[object]
                if type(registry) == "table" then registry.ImageColor3 = nil end
                object.ImageColor3 = Color3.new(1, 1, 1)
                object.ScaleType = Enum.ScaleType.Fit
                object:SetAttribute("FluffyBrandLogo", true)
            end
        end
    end
end
