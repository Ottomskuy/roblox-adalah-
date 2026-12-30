--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))

local ReceiptUI = {}

export type AwardEntry = {
	title: string,
	playerName: string,
	detail: string,
}

export type ReceiptData = {
	coverage: number,
	elapsedSeconds: number,
	gnomeBroken: boolean,
	basePay: number,
	neatnessBonus: number,
	speedBonus: number,
	fine: number,
	totalPay: number,
	clientComment: string,
	awards: { AwardEntry }?,
}

local screenGui: ScreenGui
local overlay: Frame
local detailsLabel: TextLabel
local commentLabel: TextLabel
local totalLabel: TextLabel
local roundActionRemote: RemoteEvent
local openState = false

local function formatTime(sec: number): string
	local s = math.max(0, math.floor(sec))
	local m = math.floor(s / 60)
	local rem = s % 60
	return string.format("%02d:%02d", m, rem)
end

local function setOpen(open: boolean)
	openState = open
	if overlay then
		overlay.Visible = open
	end
	if open then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	end
end

function ReceiptUI.isOpen(): boolean
	return openState
end

function ReceiptUI.show(data: ReceiptData)
	local gnomeStatus = if data.gnomeBroken then "PECAH! (Ceroboh)" else "Aman Utuh"
	local lines = {
		string.format("Kebersihan     : %.1f%%", data.coverage * 100),
		string.format("Waktu Kerja    : %s", formatTime(data.elapsedSeconds)),
		string.format("Kurcaci Taman  : %s", gnomeStatus),
		"------------------------------------",
		string.format("Upah Kontrak   : +$%d", data.basePay),
		string.format("Bonus Kerapian : +$%d", data.neatnessBonus),
		string.format("Bonus Cepat    : +$%d", data.speedBonus),
		string.format("Denda Properti : -$%d", data.fine),
	}
	detailsLabel.Text = table.concat(lines, "\n")
	totalLabel.Text = string.format("TOTAL KOMISI : $%d", data.totalPay)
	local commentText = data.clientComment
	if data.awards and #data.awards > 0 then
		local awardLines = {}
		for i = 1, math.min(3, #data.awards) do
			local a = data.awards[i]
			table.insert(awardLines, string.format("* %s: %s (%s)", a.title, a.playerName, a.detail))
		end
		commentText = commentText .. "\n" .. table.concat(awardLines, "\n")
	end
	commentLabel.Text = commentText
	setOpen(true)
end

function ReceiptUI.hide()
	setOpen(false)
end

function ReceiptUI.init(
	remotesFolder: Folder,
	onResetSnapshot: (any) -> (),
	onGnomeBroken: () -> (),
	onReceiptShown: () -> ()
)
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui") :: PlayerGui

	local roundStateRemote = remotesFolder:WaitForChild(Config.REMOTE_ROUND_STATE) :: RemoteEvent
	roundActionRemote = remotesFolder:WaitForChild(Config.REMOTE_ROUND_ACTION) :: RemoteEvent

	screenGui = Instance.new("ScreenGui")
	screenGui.Name = "OneMoreLawnReceipt"
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.DisplayOrder = 20
	screenGui.Parent = playerGui

	overlay = Instance.new("Frame")
	overlay.Name = "Overlay"
	overlay.Size = UDim2.fromScale(1, 1)
	overlay.BackgroundColor3 = Color3.fromRGB(10, 12, 10)
	overlay.BackgroundTransparency = 0.45
	overlay.Visible = false
	overlay.Parent = screenGui

	local card = Instance.new("Frame")
	card.Name = "ReceiptCard"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.fromScale(0.5, 0.5)
	card.Size = UDim2.fromOffset(440, 490)
	card.BackgroundColor3 = Color3.fromRGB(247, 244, 234)
	card.BorderSizePixel = 0
	card.Parent = overlay

	local cardStroke = Instance.new("UIStroke")
	cardStroke.Color = Color3.fromRGB(45, 48, 42)
	cardStroke.Thickness = 2
	cardStroke.Parent = card

	local header = Instance.new("TextLabel")
	header.Size = UDim2.new(1, -32, 0, 52)
	header.Position = UDim2.fromOffset(16, 16)
	header.BackgroundTransparency = 1
	header.Font = Enum.Font.RobotoMono
	header.TextSize = 18
	header.TextColor3 = Color3.fromRGB(30, 32, 28)
	header.Text = "=== STRUK TAGIHAN ===\nONE MORE LAWN SERVICE"
	header.Parent = card

	detailsLabel = Instance.new("TextLabel")
	detailsLabel.Size = UDim2.new(1, -36, 0, 168)
	detailsLabel.Position = UDim2.fromOffset(18, 76)
	detailsLabel.BackgroundTransparency = 1
	detailsLabel.Font = Enum.Font.RobotoMono
	detailsLabel.TextSize = 14
	detailsLabel.TextXAlignment = Enum.TextXAlignment.Left
	detailsLabel.TextYAlignment = Enum.TextYAlignment.Top
	detailsLabel.TextColor3 = Color3.fromRGB(36, 38, 34)
	detailsLabel.Text = ""
	detailsLabel.Parent = card

	totalLabel = Instance.new("TextLabel")
	totalLabel.Size = UDim2.new(1, -36, 0, 30)
	totalLabel.Position = UDim2.fromOffset(18, 250)
	totalLabel.BackgroundColor3 = Color3.fromRGB(232, 227, 210)
	totalLabel.BorderSizePixel = 0
	totalLabel.Font = Enum.Font.RobotoMono
	totalLabel.TextSize = 17
	totalLabel.TextColor3 = Color3.fromRGB(24, 92, 38)
	totalLabel.Text = "TOTAL KOMISI : $0"
	totalLabel.Parent = card

	commentLabel = Instance.new("TextLabel")
	commentLabel.Size = UDim2.new(1, -36, 0, 110)
	commentLabel.Position = UDim2.fromOffset(18, 290)
	commentLabel.BackgroundTransparency = 1
	commentLabel.Font = Enum.Font.RobotoMono
	commentLabel.TextSize = 13
	commentLabel.TextWrapped = true
	commentLabel.TextColor3 = Color3.fromRGB(70, 66, 58)
	commentLabel.Text = ""
	commentLabel.Parent = card

	local replayBtn = Instance.new("TextButton")
	replayBtn.Name = "ReplayButton"
	replayBtn.Size = UDim2.fromOffset(230, 42)
	replayBtn.Position = UDim2.fromOffset(18, 424)
	replayBtn.BackgroundColor3 = Color3.fromRGB(58, 128, 52)
	replayBtn.BorderSizePixel = 0
	replayBtn.Font = Enum.Font.RobotoMono
	replayBtn.TextSize = 15
	replayBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	replayBtn.Text = "ONE MORE LAWN (ULANG)"
	replayBtn.Parent = card

	local replayCorner = Instance.new("UICorner")
	replayCorner.CornerRadius = UDim.new(0, 6)
	replayCorner.Parent = replayBtn

	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.Size = UDim2.fromOffset(138, 42)
	closeBtn.Position = UDim2.fromOffset(264, 424)
	closeBtn.BackgroundColor3 = Color3.fromRGB(190, 184, 168)
	closeBtn.BorderSizePixel = 0
	closeBtn.Font = Enum.Font.RobotoMono
	closeBtn.TextSize = 14
	closeBtn.TextColor3 = Color3.fromRGB(30, 32, 28)
	closeBtn.Text = "Tutup"
	closeBtn.Parent = card

	local closeCorner = Instance.new("UICorner")
	closeCorner.CornerRadius = UDim.new(0, 6)
	closeCorner.Parent = closeBtn

	replayBtn.MouseButton1Click:Connect(function()
		setOpen(false)
		roundActionRemote:FireServer("ResetRound")
	end)

	closeBtn.MouseButton1Click:Connect(function()
		setOpen(false)
	end)

	roundStateRemote.OnClientEvent:Connect(function(kind: string, payload: any)
		if kind == "Receipt" then
			ReceiptUI.show(payload :: ReceiptData)
			onReceiptShown()
		elseif kind == "GnomeBroken" then
			onGnomeBroken()
		elseif kind == "Reset" then
			setOpen(false)
			onResetSnapshot(payload)
		end
	end)
end

return ReceiptUI
