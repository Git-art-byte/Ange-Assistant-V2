--!nocheck
-- PebbleUI: touch-first, draggable AI chat library (executor build)
-- MIT License.

local Players      = game:GetService("Players")
local UIS          = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local HttpService  = game:GetService("HttpService")

local Library = {}
Library.__index = Library

---------------------------------------------------------------- executor helpers
-- Prefer gethui(); fall back to PlayerGui.
local function getExecutorParent()
	if type(gethui) == "function" then
		local ok, parent = pcall(gethui)
		if ok and parent then return parent end
	end
	local player = Players.LocalPlayer
	if not player then
		repeat task.wait() until Players.LocalPlayer
		player = Players.LocalPlayer
	end
	return player:WaitForChild("PlayerGui")
end

local function protectGUI(gui)
	if type(syn) == "table" and type(syn.protect_gui) == "function" then
		pcall(syn.protect_gui, gui)
	elseif type(protect_gui) == "function" then
		pcall(protect_gui, gui)
	end
end

---------------------------------------------------------------- theme
local Theme = {
	Base    = Color3.fromRGB(27, 24, 38),
	Surface = Color3.fromRGB(39, 35, 54),
	Raised  = Color3.fromRGB(56, 50, 76),
	Text    = Color3.fromRGB(242, 240, 248),
	Muted   = Color3.fromRGB(163, 156, 184),
	Accent  = Color3.fromRGB(110, 231, 183),
	OnAccent= Color3.fromRGB(18, 40, 32),
}

---------------------------------------------------------------- helpers
local function make(class, props, children)
	local obj = Instance.new(class)
	if obj:IsA("GuiObject") then obj.BorderSizePixel = 0 end
	if obj:IsA("GuiButton") then obj.AutoButtonColor = false end
	for k, v in pairs(props or {}) do obj[k] = v end
	for _, child in ipairs(children or {}) do child.Parent = obj end
	return obj
end

local function corner(r)
	return make("UICorner", { CornerRadius = UDim.new(0, r) })
end

local function pad(x, y)
	return make("UIPadding", {
		PaddingLeft = UDim.new(0, x), PaddingRight = UDim.new(0, x),
		PaddingTop = UDim.new(0, y), PaddingBottom = UDim.new(0, y),
	})
end

local function list(gap, horizontal)
	return make("UIListLayout", {
		Padding = UDim.new(0, gap),
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = horizontal and Enum.FillDirection.Horizontal or Enum.FillDirection.Vertical,
	})
end

local function textProps(extra)
	local props = {
		BackgroundTransparency = 1, Font = Enum.Font.BuilderSans,
		TextSize = 16, TextColor3 = Theme.Text,
	}
	for k, v in pairs(extra) do props[k] = v end
	return props
end

local function button(text, extra)
	local props = textProps({
		Text = text, BackgroundTransparency = 0,
		BackgroundColor3 = Theme.Raised, Font = Enum.Font.BuilderSansMedium,
	})
	for k, v in pairs(extra or {}) do props[k] = v end
	return make("TextButton", props, { corner(12) })
end

local function scroller(extra)
	local props = {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
		CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 3, ScrollBarImageColor3 = Theme.Muted,
	}
	for k, v in pairs(extra or {}) do props[k] = v end
	return make("ScrollingFrame", props, { list(8), pad(4, 4) })
end

local function clear(frame)
	for _, child in ipairs(frame:GetChildren()) do
		if child:IsA("GuiObject") then child:Destroy() end
	end
end

---------------------------------------------------------------- window
function Library.new(options)
	options = options or {}
	local self = setmetatable({}, Library)
	self.connections, self.tabs, self.chats = {}, {}, {}
	self.accent = options.Accent or Theme.Accent

	-- [EXECUTOR ADAPTATION] use gethui() when available
	local parent = getExecutorParent()
	self.gui = make("ScreenGui", {
		Name = "PebbleUI", ResetOnSpawn = false, DisplayOrder = 10,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling, Parent = parent,
	})
	protectGUI(self.gui)

	-- [EXECUTOR ADAPTATION] bounded wait so we never hang forever
	local waited = 0
	while self.gui.AbsoluteSize.X == 0 and waited < 5 do
		task.wait(0.05)
		waited = waited + 0.05
	end

	self.window = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = Theme.Base,
		Active = true, ClipsDescendants = true, Parent = self.gui,
	}, { corner(22), make("UIStroke", { Color = Theme.Raised, Thickness = 1.5 }) })

	-- header (the left part is the drag handle)
	local handle = make("Frame", {
		BackgroundTransparency = 1, Active = true,
		Size = UDim2.new(1, -104, 0, 50), Parent = self.window,
	})
	make("TextLabel", textProps({
		Text = options.Title or "Pebble AI", Font = Enum.Font.BuilderSansBold,
		TextSize = 19, TextXAlignment = Enum.TextXAlignment.Left,
		Position = UDim2.fromOffset(18, 0), Size = UDim2.new(1, -18, 1, 0),
		TextTruncate = Enum.TextTruncate.AtEnd, Parent = handle,
	}))

	local newButton = button("+", {
		Position = UDim2.new(1, -96, 0, 5), Size = UDim2.fromOffset(40, 40),
		TextSize = 24, Parent = self.window,
	})
	local minButton = button("–", {
		Position = UDim2.new(1, -50, 0, 5), Size = UDim2.fromOffset(40, 40),
		TextSize = 24, Parent = self.window,
	})

	self.pages = make("Frame", {
		BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 54),
		Size = UDim2.new(1, -20, 1, -116), Parent = self.window,
	})

	self.tabBar = make("Frame", {
		BackgroundColor3 = Theme.Surface, Position = UDim2.new(0, 10, 1, -56),
		Size = UDim2.new(1, -20, 0, 46), Parent = self.window,
	}, { corner(23), pad(4, 4), list(0, true) })

	-- minimized orb
	self.orb = button("AI", {
		AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(56, 56),
		BackgroundColor3 = self.accent, TextColor3 = Theme.OnAccent,
		Font = Enum.Font.BuilderSansBold, TextSize = 20,
		Visible = false, Parent = self.gui,
	})
	self.orb.UICorner.CornerRadius = UDim.new(1, 0)

	self:_buildChat()
	self:_buildHistory()

	newButton.Activated:Connect(function() self:NewChat() end)
	minButton.Activated:Connect(function() self:Minimize() end)

	self:_drag(handle, self.window)
	local wasDragged = self:_drag(self.orb, self.orb)
	self.orb.Activated:Connect(function()
		if not wasDragged() then self:Open() end
	end)

	self:_fit()
	local screen = self.gui.AbsoluteSize
	self.window.Position = UDim2.fromOffset(screen.X / 2, screen.Y / 2)
	self.orb.Position    = UDim2.fromOffset(40, screen.Y / 2)
	self:_connect(self.gui:GetPropertyChangedSignal("AbsoluteSize"), function() self:_fit() end)
	self:_watchKeyboard()

	self:NewChat()
	return self
end

function Library:_connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(self.connections, c)
	return c
end

function Library:_clamp(obj, x, y)
	local screen, size = self.gui.AbsoluteSize, obj.AbsoluteSize
	local hx, hy = size.X / 2, size.Y / 2
	return UDim2.fromOffset(
		math.clamp(x, hx, math.max(hx, screen.X - hx)),
		math.clamp(y, hy, math.max(hy, screen.Y - hy))
	)
end

function Library:_fit()
	local screen = self.gui.AbsoluteSize
	self.window.Size = UDim2.fromOffset(
		math.min(390, screen.X - 16), math.min(470, screen.Y - 16))
	local p = self.window.Position
	if p.X.Offset > 0 then
		task.defer(function()
			if self.gui.Parent then
				self.window.Position = self:_clamp(self.window, p.X.Offset, p.Y.Offset)
			end
		end)
	end
end

function Library:_drag(handle, target)
	local active, startInput, startPos, moved
	handle.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.Touch or t == Enum.UserInputType.MouseButton1 then
			active, startInput, moved = input, input.Position, false
			startPos = target.Position
		end
	end)
	self:_connect(UIS.InputChanged, function(input)
		if not active then return end
		local isMouse = active.UserInputType == Enum.UserInputType.MouseButton1
			and input.UserInputType == Enum.UserInputType.MouseMovement
		if input ~= active and not isMouse then return end
		local d = input.Position - startInput
		if d.Magnitude > 8 then moved = true end
		target.Position = self:_clamp(target, startPos.X.Offset + d.X, startPos.Y.Offset + d.Y)
	end)
	self:_connect(UIS.InputEnded, function(input)
		if input == active or (active and input.UserInputType == Enum.UserInputType.MouseButton1) then
			active = nil
		end
	end)
	return function() return moved end
end

-- [EXECUTOR ADAPTATION] fully guarded keyboard shift
function Library:_watchKeyboard()
	local saved
	local ok = pcall(function()
		self:_connect(UIS:GetPropertyChangedSignal("OnScreenKeyboardVisible"), function()
			task.delay(0.2, function()
				if not self.gui.Parent then return end
				if not self.input or not self.input:IsFocused() then return end
				local kbPos = UIS.OnScreenKeyboardPosition
				if UIS.OnScreenKeyboardVisible and kbPos then
					saved = saved or self.window.Position
					local room = math.max(190, kbPos.Y - 70)
					local height = math.min(self.window.AbsoluteSize.Y, room)
					self.window.Size = UDim2.fromOffset(self.window.AbsoluteSize.X, height)
					self.window.Position = UDim2.fromOffset(self.window.Position.X.Offset, height / 2 + 4)
				elseif saved then
					self.window.Position, saved = saved, nil
					self:_fit()
				end
			end)
		end)
	end)
	-- If the executor/platform doesn't expose the keyboard API, just skip it.
	if not ok then return end
end

---------------------------------------------------------------- tabs
function Library:_page(name)
	local page = make("Frame", {
		BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1),
		Visible = false, Parent = self.pages,
	})
	local tab = button(name, {
		BackgroundTransparency = 1, TextColor3 = Theme.Muted,
		BackgroundColor3 = self.accent, LayoutOrder = #self.tabs + 1,
		TextTruncate = Enum.TextTruncate.AtEnd, Parent = self.tabBar,
	})
	tab.UICorner.CornerRadius = UDim.new(1, 0)
	table.insert(self.tabs, { name = name, page = page, button = tab })
	for _, t in ipairs(self.tabs) do
		t.button.Size = UDim2.fromScale(1 / #self.tabs, 1)
	end
	tab.Activated:Connect(function() self:SelectTab(name) end)
	return page
end

function Library:SelectTab(name)
	for _, t in ipairs(self.tabs) do
		local on = t.name == name
		t.page.Visible = on
		t.button.TextColor3 = on and Theme.OnAccent or Theme.Muted
		TweenService:Create(t.button, TweenInfo.new(0.15),
			{ BackgroundTransparency = on and 0 or 1 }):Play()
	end
	if name == "History" then self:_renderHistory() end
end

function Library:AddTab(name)
	local body = scroller({ Parent = self:_page(name) })
	local order = 0
	local function place(obj)
		order = order + 1
		obj.LayoutOrder, obj.Parent = order, body
		return obj
	end
	local tab = {}

	function tab:AddLabel(text)
		return place(make("TextLabel", textProps({
			Text = text, TextColor3 = Theme.Muted, TextWrapped = true,
			AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.new(1, 0, 0, 0),
			TextXAlignment = Enum.TextXAlignment.Left,
		})))
	end

	function tab:AddButton(text, callback)
		local b = place(button(text, { Size = UDim2.new(1, 0, 0, 44) }))
		b.Activated:Connect(function() task.spawn(callback) end)
		return b
	end

	local accent = self.accent
	function tab:AddToggle(text, default, callback)
		local value = default == true
		local b = place(button("", { Size = UDim2.new(1, 0, 0, 44) }))
		local function paint()
			b.Text = text .. (value and ": on" or ": off")
			b.TextColor3 = value and accent or Theme.Text
		end
		b.Activated:Connect(function()
			value = not value
			paint()
			if callback then task.spawn(callback, value) end
		end)
		paint()
		return b
	end

	return tab
end

---------------------------------------------------------------- chat
function Library:_buildChat()
	local page = self:_page("Chat")
	self.messages = scroller({ Size = UDim2.new(1, 0, 1, -52), Parent = page })

	local bar = make("Frame", {
		BackgroundColor3 = Theme.Surface, Position = UDim2.new(0, 0, 1, -46),
		Size = UDim2.new(1, 0, 0, 44), Parent = page,
	}, { corner(14) })
	self.input = make("TextBox", textProps({
		Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -86, 1, 0),
		PlaceholderText = "Message", PlaceholderColor3 = Theme.Muted, Text = "",
		TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false,
		ClipsDescendants = true, Parent = bar,
	}))
	local send = button("Send", {
		Position = UDim2.new(1, -68, 0, 4), Size = UDim2.fromOffset(64, 36),
		BackgroundColor3 = self.accent, TextColor3 = Theme.OnAccent, Parent = bar,
	})

	send.Activated:Connect(function() self:Send(self.input.Text) end)
	self.input.FocusLost:Connect(function(enter)
		if enter then self:Send(self.input.Text) end
	end)
end

function Library:_bubble(role, text, order)
	local mine = role == "user"
	local row = make("Frame", {
		BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.new(1, 0, 0, 0), LayoutOrder = order, Parent = self.messages,
	})
	local width = math.max(160, (self.window.Size.X.Offset - 28) * 0.82)
	make("TextLabel", textProps({
		Text = text, TextWrapped = true, RichText = false,
		AutomaticSize = Enum.AutomaticSize.XY,
		AnchorPoint = Vector2.new(mine and 1 or 0, 0),
		Position = UDim2.fromScale(mine and 1 or 0, 0),
		BackgroundTransparency = 0,
		BackgroundColor3 = mine and self.accent or Theme.Surface,
		TextColor3 = mine and Theme.OnAccent or Theme.Text,
		TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
	}), { corner(14), pad(12, 9), make("UISizeConstraint", { MaxSize = Vector2.new(width, math.huge) }) })
end

function Library:_render()
	if not self.messages then return end
	clear(self.messages)
	local chat = self.current
	if #chat.messages == 0 then
		self:_bubble("ai", "Ask me anything to start this chat.", 1)
	end
	for i, m in ipairs(chat.messages) do
		self:_bubble(m.role, m.text, i)
	end
	if chat.busy then
		self:_bubble("ai", "Thinking…", #chat.messages + 1)
	end
	task.delay(0.05, function()
		if self.messages then
			self.messages.CanvasPosition = Vector2.new(0, 1e6)
		end
	end)
end

function Library:OnSend(handler)
	self.handler = handler
end

function Library:Send(text)
	text = string.match(text or "", "^%s*(.-)%s*$")
	local chat = self.current
	if text == "" or chat.busy then return end
	self.input.Text = ""
	if #chat.messages == 0 then
		local cut = utf8.offset(text, 29)
		chat.title = cut and (string.sub(text, 1, cut - 1) .. "…") or text
	end
	table.insert(chat.messages, { role = "user", text = text })
	chat.busy = true
	self:_render()
	self:_changed()

	task.spawn(function()
		local ok, reply = false, nil
		if self.handler then ok, reply = pcall(self.handler, text, chat.id) end
		if not ok or type(reply) ~= "string" then
			warn("PebbleUI: no reply", reply)
			reply = "No reply came back. Send your message again in a moment."
		end
		chat.busy = false
		if not self.gui or not self.gui.Parent or not table.find(self.chats, chat) then return end
		table.insert(chat.messages, { role = "ai", text = reply })
		if self.current == chat then self:_render() end
		self:_changed()
	end)
end

---------------------------------------------------------------- history
function Library:_buildHistory()
	self.history = scroller({ Parent = self:_page("History") })
end

function Library:_renderHistory()
	clear(self.history)
	local order = 0
	for i = #self.chats, 1, -1 do
		local chat = self.chats[i]
		if #chat.messages > 0 then
			order = order + 1
			local row = make("Frame", {
				BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 46),
				LayoutOrder = order, Parent = self.history,
			})
			local open = button(chat.title, {
				Size = UDim2.new(1, -52, 1, 0), TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd, Parent = row,
				BackgroundColor3 = chat == self.current and Theme.Raised or Theme.Surface,
			})
			pad(12, 0).Parent = open
			local delete = button("×", {
				Position = UDim2.new(1, -46, 0, 0), Size = UDim2.fromOffset(46, 46),
				BackgroundColor3 = Theme.Surface, TextSize = 24, Parent = row,
			})
			open.Activated:Connect(function() self:OpenChat(chat.id) end)
			delete.Activated:Connect(function() self:DeleteChat(chat.id) end)
		end
	end
	if order == 0 then
		make("TextLabel", textProps({
			Text = "Your chats will show up here.", TextColor3 = Theme.Muted,
			Size = UDim2.new(1, 0, 0, 40), Parent = self.history,
		}))
	end
end

function Library:NewChat()
	local last = self.chats[#self.chats]
	if not last or #last.messages > 0 then
		last = { id = HttpService:GenerateGUID(false), title = "New chat", messages = {} }
		table.insert(self.chats, last)
	end
	self.current = last
	self:_render()
	self:SelectTab("Chat")
end

function Library:OpenChat(id)
	for _, chat in ipairs(self.chats) do
		if chat.id == id then
			self.current = chat
			self:_render()
			self:SelectTab("Chat")
			return
		end
	end
end

function Library:DeleteChat(id)
	for i, chat in ipairs(self.chats) do
		if chat.id == id then
			table.remove(self.chats, i)
			if chat == self.current then
				self:NewChat()
				self:SelectTab("History")
			else
				self:_renderHistory()
			end
			self:_changed()
			return
		end
	end
end

---------------------------------------------------------------- saving + window control
function Library:GetHistory()
	local out = {}
	for _, chat in ipairs(self.chats) do
		if #chat.messages > 0 then
			local messages = {}
			for _, m in ipairs(chat.messages) do
				table.insert(messages, { role = m.role, text = m.text })
			end
			table.insert(out, { id = chat.id, title = chat.title, messages = messages })
		end
	end
	return out
end

function Library:LoadHistory(data)
	self.chats = {}
	for _, chat in ipairs(data) do
		table.insert(self.chats, { id = chat.id, title = chat.title, messages = table.clone(chat.messages) })
	end
	self:NewChat()
end

function Library:OnHistoryChanged(callback)
	self.changed = callback
end

function Library:_changed()
	if self.changed then task.spawn(self.changed, self:GetHistory()) end
end

function Library:Minimize()
	self.window.Visible, self.orb.Visible = false, true
end

function Library:Open()
	self.window.Visible, self.orb.Visible = true, false
end

function Library:Destroy()
	for _, c in ipairs(self.connections) do c:Disconnect() end
	self.connections = {}
	if self.gui then self.gui:Destroy() end
	self.gui = nil
end

return Library
