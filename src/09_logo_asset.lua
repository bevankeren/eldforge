-- User-approved 256px UI copy; the original PNG remains in assets/fluffy-logo.png.
do
    local branding = {
        asset = "assets/fluffy-logo-ui.png",
        url = "https://raw.githubusercontent.com/bevankeren/eldforge/refs/heads/main/assets/fluffy-logo-ui.png",
        cache = "FluffyHubLogo-a15c144f340e.png",
        sha256 = "a15c144f340eba24df14393d3f1140db87ff19bd993e118a5974f3134a3d6e6d",
        bytes = 49117,
        state = "UNRESOLVED",
        revision = "native-logo-v2",
    }
    -- Keep the supplied design, pink color and dark background; no AI redrawing.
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
            if type(isfile) == "function" then
                local ok, exists = pcall(isfile, path)
                if not ok or not exists then return nil end
            elseif type(readfile) ~= "function" then return nil end
            if type(readfile) == "function" then
                local readOK, data = pcall(readfile, path)
                if not readOK or not validLogo(data) then return nil end
            end
            local publishPath = path
            if path ~= branding.cache and type(readfile) == "function" and type(writefile) == "function" then
                local copied = pcall(function() writefile(branding.cache, readfile(path)) end)
                if copied then publishPath = branding.cache end
            end
            local registered, image = pcall(register, publishPath)
            if registered and type(image) == "string" and image ~= "" then
                branding.image, branding.state = image, "REGISTERED"
                branding.lastError = nil
                return image
            end
            branding.lastError = tostring(image)
            return nil
        end
        for _, path in ipairs({ branding.cache, branding.asset, "eldforge/" .. branding.asset }) do
            local image = loadFile(path)
            if image then return image end
        end
        if type(writefile) ~= "function" then
            branding.state = "MISSING_ASSET_FILESYSTEM"
            return nil
        end
        local ok, result = pcall(function()
            local url = branding.url .. "?v=a15c144f340e"
            local data
            local http = request or http_request or (syn and syn.request)
            if type(http) == "function" then
                local requested, response = pcall(http, { Url = url, Method = "GET" })
                if requested and type(response) == "table" and response.StatusCode == 200 and validLogo(response.Body) then
                    data = response.Body
                    branding.transport = "request"
                end
            end
            if not data then
                data = game:HttpGet(url)
                branding.transport = "HttpGet"
            end
            assert(validLogo(data), "Logo download did not return the expected UI PNG")
            -- Some custom-asset publishers reject nested paths. Publish a flat filename.
            writefile(branding.cache, data)
            return loadFile(branding.cache)
        end)
        if ok and result then return result end
        branding.state = "UNAVAILABLE"
        branding.lastError = ok and (branding.lastError or "Asset registration unavailable") or tostring(result)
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
        -- Older cached library builds can silently ignore WindowInfo.Icon. Mount a
        -- native ImageLabel in the real header instead of relying on icon parsing.
        local holder
        for _, object in ipairs(gui:GetDescendants()) do
            if object:IsA("TextLabel") and object.Text == "Fluffy Hub" then
                local parent = object.Parent
                for _ = 1, 4 do
                    if not parent then break end
                    local layout = parent:FindFirstChildOfClass("UIListLayout")
                    if layout and layout.FillDirection == Enum.FillDirection.Horizontal then holder = parent; break end
                    parent = parent.Parent
                end
                if holder then break end
            end
        end
        if not holder then branding.mountState = "HEADER_NOT_FOUND"; return end
        local logo = holder:FindFirstChild("FluffyBrandLogo")
        if not logo then
            logo = Instance.new("ImageLabel")
            logo.Name = "FluffyBrandLogo"
            logo.BackgroundTransparency = 1
            logo.Size = UDim2.fromOffset(30, 30)
            logo.LayoutOrder = -1
            logo.Parent = holder
        end
        logo.Image, logo.ImageColor3, logo.ScaleType = image, Color3.new(1, 1, 1), Enum.ScaleType.Fit
        logo:SetAttribute("FluffyBrandLogo", true)
        for _, object in ipairs(holder:GetChildren()) do
            if object ~= logo and (object:IsA("ImageLabel")
                or (object:IsA("TextLabel") and (object.Text == "F" or object.Text == "FH"))) then
                object.Visible = false
            end
        end
        branding.headerImage, branding.mountState, branding.state = logo, "MOUNTED", "LOADING"
        -- Desktop minimized handles use a TextButton, not ToggleButtonIcon.
        -- Keep its original click/drag behavior and replace only the text artwork.
        for _, object in ipairs(gui:GetDescendants()) do
            if object:IsA("TextLabel") and object.Text:find("Fluffy Hub", 1, true) == 1 and object.Parent:IsA("TextButton") then
                local button = object.Parent
                local menuLogo = button:FindFirstChild("FluffyBrandMenuLogo")
                if not menuLogo then
                    menuLogo = Instance.new("ImageLabel")
                    menuLogo.Name = "FluffyBrandMenuLogo"
                    menuLogo.BackgroundTransparency = 1
                    menuLogo.Size = UDim2.fromOffset(26, 26)
                    menuLogo.Parent = button
                end
                menuLogo.AnchorPoint = Vector2.new(0, 0.5)
                menuLogo.Position = UDim2.new(0, 12, 0.5, 0)
                menuLogo.Image, menuLogo.ImageColor3, menuLogo.ScaleType = image, Color3.new(1, 1, 1), Enum.ScaleType.Fit
                menuLogo:SetAttribute("FluffyBrandLogo", true)
                for _, label in ipairs(button:GetChildren()) do
                    if label:IsA("TextLabel") then
                        if label.Text:find("Fluffy Hub", 1, true) == 1 then label.Visible = true; label.TextTransparency = 0 end
                        if not label:GetAttribute("FluffyLogoTextOffsetApplied") then
                            label.Position = UDim2.new(label.Position.X.Scale, label.Position.X.Offset + 15,
                                label.Position.Y.Scale, label.Position.Y.Offset)
                            label:SetAttribute("FluffyLogoTextOffsetApplied", true)
                        end
                    end
                end
                branding.menuImage = menuLogo
            end
        end
        -- A registered URI is not proof that Roblox decoded and displayed it.
        if type(EldforgeHub.regConn) == "function" then
            local function loaded()
                if logo.IsLoaded then branding.state = "READY" end
            end
            if branding.watchedImage ~= logo then
                if branding.loadConnection then branding.loadConnection:Disconnect() end
                branding.watchedImage = logo
                branding.loadConnection = EldforgeHub.regConn(logo:GetPropertyChangedSignal("IsLoaded"):Connect(loaded))
                if task and type(task.delay) == "function" then
                    local timer = task.delay(8, function()
                        if type(EldforgeHub.isAliveEpoch) == "function" and not EldforgeHub.isAliveEpoch() then return end
                        if logo.Parent then
                            if logo.IsLoaded then
                                branding.state = "READY"
                            else
                                branding.state = "LOAD_FAILED"
                                if type(EldforgeHub.notify) == "function" then
                                    EldforgeHub.notify("Logo", "Executor belum berhasil memuat gambar logo.", 5)
                                end
                            end
                        end
                    end)
                    if type(EldforgeHub.Threads) == "table" then table.insert(EldforgeHub.Threads, timer) end
                end
            end
            loaded()
        end
    end
end
