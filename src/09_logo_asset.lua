-- User-approved 256px UI copy; the original PNG remains in assets/fluffy-logo.png.
do
    local branding = {
        asset = "assets/fluffy-logo-ui.png",
        url = "https://raw.githubusercontent.com/bevankeren/eldforge/refs/heads/main/assets/fluffy-logo-ui.png",
        cache = "ClientBrandLogo-a15c144f340e.png",
        sha256 = "a15c144f340eba24df14393d3f1140db87ff19bd993e118a5974f3134a3d6e6d",
        bytes = 49117,
        state = "UNRESOLVED",
        revision = "native-logo-v2",
    }
    -- Keep the supplied design, pink color and dark background; no AI redrawing.
    ClientCtx.Branding = branding

    local function validLogo(data)
        return type(data) == "string" and #data == branding.bytes
            and data:sub(1, 8) == "\137PNG\r\n\26\n"
    end

    function ClientCtx.resolveBrandLogo(allowNetwork)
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
        if allowNetwork == false then
            return nil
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

    function ClientCtx.styleBrandLogoImages(image)
        local library = ClientCtx.Library
        local gui = library and library.ScreenGui
        if not image or not gui then return end
        -- Single pass over UI descendants instead of three separate full traversals.
        local holder, menuButton = nil, nil
        for _, object in ipairs(gui:GetDescendants()) do
            if (object:IsA("ImageLabel") or object:IsA("ImageButton")) and object.Image == image then
                -- The menu icon is normally theme-tinted; this artwork must remain pink.
                local registry = library.Registry and library.Registry[object]
                if type(registry) == "table" then registry.ImageColor3 = nil end
                object.ImageColor3 = Color3.new(1, 1, 1)
                object.ScaleType = Enum.ScaleType.Fit
                object:SetAttribute("ClientBrandLogo", true)
            elseif object:IsA("TextLabel") then
                if not holder and object.Text == "Fluffy" then
                    local parent = object.Parent
                    for _ = 1, 4 do
                        if not parent then break end
                        local layout = parent:FindFirstChildOfClass("UIListLayout")
                        if layout and layout.FillDirection == Enum.FillDirection.Horizontal then holder = parent; break end
                        parent = parent.Parent
                    end
                end
                if not menuButton and object.Text:find("Fluffy", 1, true) == 1 and object.Parent and object.Parent:IsA("TextButton") then
                    menuButton = object.Parent
                end
            end
        end
        if not holder then branding.mountState = "HEADER_NOT_FOUND"; return end
        local logo = holder:FindFirstChild("ClientBrandLogo")
        if not logo then
            logo = Instance.new("ImageLabel")
            logo.Name = "ClientBrandLogo"
            logo.BackgroundTransparency = 1
            logo.BorderSizePixel = 0
            logo.ClipsDescendants = true
            logo.Size = UDim2.fromOffset(26, 26)
            logo.LayoutOrder = -1
            logo.Parent = holder
            Instance.new("UICorner", logo).CornerRadius = UDim.new(0, 7)
        end
        logo.Image, logo.ImageColor3, logo.ScaleType = image, Color3.new(1, 1, 1), Enum.ScaleType.Fit
        logo:SetAttribute("ClientBrandLogo", true)
        for _, object in ipairs(holder:GetChildren()) do
            if object ~= logo and (object:IsA("ImageLabel")
                or (object:IsA("TextLabel") and (object.Text == "F" or object.Text == "FH"))) then
                object.Visible = false
            end
        end
        branding.headerImage, branding.mountState, branding.state = logo, "MOUNTED", "LOADING"

        -- Minimalist single-line graphite pill rendered inside a centered card so library
        -- Size/MouseEnter tweens can never resize, distort, or jitter the visible pill.
        if menuButton then
            if library.Registry and type(library.Registry[menuButton]) == "table" then
                library.Registry[menuButton].BackgroundColor3 = nil
                library.Registry[menuButton].TextColor3 = nil
            end
            menuButton.AutoButtonColor = false
            menuButton.ClipsDescendants = false
            menuButton.BackgroundTransparency = 1

            -- Disable library hover listeners on menuButton so hovering never triggers size/position jitter
            if type(getconnections) == "function" then
                for _, sig in ipairs({ menuButton.MouseEnter, menuButton.MouseLeave }) do
                    local okC, list = pcall(getconnections, sig)
                    if okC and type(list) == "table" then
                        for _, c in ipairs(list) do
                            pcall(function() c:Disable() end)
                        end
                    end
                end
            end

            -- Hide legacy library chrome/labels while preserving native click & drag on menuButton
            for _, ch in ipairs(menuButton:GetChildren()) do
                if ch:IsA("UIScale") or ch.Name == "ClientPillGradient" or ch.Name == "ClientBrandMenuLogo" or ch.Name == "ClientPillContent" or ch.Name == "ClientPillCard" then
                    pcall(function() ch:Destroy() end)
                elseif ch:IsA("TextLabel") then
                    ch.Visible = false
                elseif ch:IsA("UIStroke") then
                    if library.Registry and type(library.Registry[ch]) == "table" then
                        library.Registry[ch].Color = nil
                    end
                    ch.Enabled = false
                    ch.Transparency = 1
                    if type(ClientCtx.regConn) == "function" then
                        ClientCtx.regConn(ch:GetPropertyChangedSignal("Transparency"):Connect(function()
                            if ch.Transparency ~= 1 then ch.Transparency = 1 end
                        end))
                        ClientCtx.regConn(ch:GetPropertyChangedSignal("Enabled"):Connect(function()
                            if ch.Enabled then ch.Enabled = false end
                        end))
                    end
                end
            end
            -- Prevent BeverlyLIB minimize fade-in tween from flashing the old 169x40 button background
            if type(ClientCtx.regConn) == "function" then
                ClientCtx.regConn(menuButton:GetPropertyChangedSignal("BackgroundTransparency"):Connect(function()
                    if menuButton.BackgroundTransparency ~= 1 then
                        menuButton.BackgroundTransparency = 1
                    end
                end))
            end

            local card = Instance.new("Frame")
            card.Name = "ClientPillCard"
            card.AnchorPoint = Vector2.new(0.5, 0.5)
            card.Position = UDim2.fromScale(0.5, 0.5)
            card.AutomaticSize = Enum.AutomaticSize.X
            card.Size = UDim2.fromOffset(0, 34)
            card.BackgroundColor3 = Color3.fromRGB(17, 18, 23)
            card.BackgroundTransparency = 0.06
            card.BorderSizePixel = 0
            card.ZIndex = 4
            card.Parent = menuButton
            Instance.new("UICorner", card).CornerRadius = UDim.new(1, 0)

            local pillStroke = Instance.new("UIStroke", card)
            pillStroke.Color = Color3.fromRGB(58, 62, 76)
            pillStroke.Thickness = 1
            pillStroke.Transparency = 0.22

            local pad = Instance.new("UIPadding", card)
            pad.PaddingLeft = UDim.new(0, 8)
            pad.PaddingRight = UDim.new(0, 13)

            local layout = Instance.new("UIListLayout", card)
            layout.FillDirection = Enum.FillDirection.Horizontal
            layout.VerticalAlignment = Enum.VerticalAlignment.Center
            layout.SortOrder = Enum.SortOrder.LayoutOrder
            layout.Padding = UDim.new(0, 8)

            local menuLogo = Instance.new("ImageLabel")
            menuLogo.Name = "ClientBrandMenuLogo"
            menuLogo.LayoutOrder = 1
            menuLogo.Size = UDim2.fromOffset(20, 20)
            menuLogo.BackgroundTransparency = 1
            menuLogo.ClipsDescendants = true
            menuLogo.Image = image
            menuLogo.ImageColor3 = Color3.new(1, 1, 1)
            menuLogo.ScaleType = Enum.ScaleType.Fit
            menuLogo.ZIndex = 5
            menuLogo:SetAttribute("ClientBrandLogo", true)
            menuLogo.Parent = card
            Instance.new("UICorner", menuLogo).CornerRadius = UDim.new(1, 0)

            local titleLbl = Instance.new("TextLabel")
            titleLbl.Name = "Title"
            titleLbl.LayoutOrder = 2
            titleLbl.AutomaticSize = Enum.AutomaticSize.X
            titleLbl.Size = UDim2.fromOffset(0, 20)
            titleLbl.BackgroundTransparency = 1
            titleLbl.Font = Enum.Font.GothamBold
            titleLbl.Text = "Fluffy"
            titleLbl.TextSize = 13
            titleLbl.TextColor3 = Color3.fromRGB(238, 240, 246)
            titleLbl.ZIndex = 5
            titleLbl.Parent = card

            local sep = Instance.new("Frame")
            sep.Name = "Sep"
            sep.LayoutOrder = 3
            sep.Size = UDim2.fromOffset(1, 12)
            sep.BackgroundColor3 = Color3.fromRGB(64, 68, 82)
            sep.BorderSizePixel = 0
            sep.ZIndex = 5
            sep.Parent = card

            local statusLbl = Instance.new("TextLabel")
            statusLbl.Name = "Subtitle"
            statusLbl.LayoutOrder = 4
            statusLbl.AutomaticSize = Enum.AutomaticSize.X
            statusLbl.Size = UDim2.fromOffset(0, 20)
            statusLbl.BackgroundTransparency = 1
            statusLbl.Font = Enum.Font.GothamMedium
            statusLbl.Text = "-- fps · -- ms"
            statusLbl.TextSize = 12
            statusLbl.TextColor3 = Color3.fromRGB(156, 163, 180)
            statusLbl.ZIndex = 5
            statusLbl.Parent = card

            -- Motionless, color-only hover highlight
            local hoverInfo = TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            if type(ClientCtx.regConn) == "function" then
                ClientCtx.regConn(menuButton.MouseEnter:Connect(function()
                    pcall(function()
                        TweenService:Create(card, hoverInfo, { BackgroundColor3 = Color3.fromRGB(25, 27, 34) }):Play()
                        TweenService:Create(pillStroke, hoverInfo, { Color = Color3.fromRGB(96, 102, 122), Transparency = 0.06 }):Play()
                    end)
                end))
                ClientCtx.regConn(menuButton.MouseLeave:Connect(function()
                    pcall(function()
                        TweenService:Create(card, hoverInfo, { BackgroundColor3 = Color3.fromRGB(17, 18, 23) }):Play()
                        TweenService:Create(pillStroke, hoverInfo, { Color = Color3.fromRGB(58, 62, 76), Transparency = 0.22 }):Play()
                    end)
                end))
            end

            ClientCtx.updateMenuPill = function(statusText, statusColor)
                if not menuButton or not menuButton.Parent then return end
                menuButton.BackgroundTransparency = 1
                for _, child in ipairs(menuButton:GetChildren()) do
                    if child:IsA("TextLabel") then child.Visible = false end
                end
                if type(statusText) == "string" and statusText ~= "" then
                    statusLbl.Text = statusText
                end
                if typeof(statusColor) == "Color3" then
                    statusLbl.TextColor3 = statusColor
                end
            end

            branding.menuImage = menuLogo
            branding.menuButton = menuButton
            branding.menuCard = card
        end
        -- A registered URI is not proof that Roblox decoded and displayed it.
        if type(ClientCtx.regConn) == "function" then
            local function loaded()
                if logo.IsLoaded then branding.state = "READY" end
            end
            if branding.watchedImage ~= logo then
                if branding.loadConnection then branding.loadConnection:Disconnect() end
                branding.watchedImage = logo
                branding.loadConnection = ClientCtx.regConn(logo:GetPropertyChangedSignal("IsLoaded"):Connect(loaded))
                if task and type(task.delay) == "function" then
                    local timer = task.delay(8, function()
                        if type(ClientCtx.isAliveEpoch) == "function" and not ClientCtx.isAliveEpoch() then return end
                        if logo.Parent then
                            if logo.IsLoaded then
                                branding.state = "READY"
                            else
                                branding.state = "LOAD_FAILED"
                                if type(ClientCtx.notify) == "function" then
                                    ClientCtx.notify("Logo", "Executor failed to load logo image.", 5)
                                end
                            end
                        end
                    end)
                    if type(ClientCtx.Threads) == "table" then table.insert(ClientCtx.Threads, timer) end
                end
            end
            loaded()
        end
    end
end
