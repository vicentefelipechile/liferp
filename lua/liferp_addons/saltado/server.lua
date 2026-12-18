-- =========================================================================================================
-- LifeRP / lua/liferp_addons/saltado/server.lua
-- Loader bridge for the saltado example addon. The implementation lives in
-- lua/liferp_custom/saltado/miaddon.lua; this file exists only so the addon
-- loader (which discovers lua/liferp_addons/) loads it on the server.
-- =========================================================================================================

include("liferp_custom/saltado/miaddon.lua")
