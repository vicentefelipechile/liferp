-- =========================================================================================================
-- LifeRP / server/inventory/context.lua
-- Item definitions, grid instances, containers, equipment, world entities and recovery.
-- =========================================================================================================

-- Forward declarations: assigned by the module init or the defining file further down.
local Storage, snapshot

LifeRP = LifeRP or {}
LifeRP.Internal = LifeRP.Internal or {}

-- =========================================================================================================
-- Imports
-- =========================================================================================================

Core = LifeRP.Core
U = LifeRP.Internal.Util
Enums = LifeRP.Enums
Grid = LifeRP.Internal.Grid
A = LifeRP.Internal.Admin

-- =========================================================================================================
-- Constants
-- =========================================================================================================

INVENTORY = {}
SERVICE = {}
definitions = {}
adapters = {}
worldEntities = {}
respawnQueue = {}
reconciling = false
shuttingDown = false

LOCATION = Enums.InventoryLocation
BAG_KIND = Enums.ContainerKind.BAG
POCKET_KIND = Enums.ContainerKind.POCKET
ATTACHED_KIND = Enums.ContainerKind.ATTACHED
CONFISCATED_KIND = Enums.ContainerKind.CONFISCATED
ITEM_USE = Enums.ItemUse
POCKET_DEFINITION = "pocket"

