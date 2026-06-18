-- Expose :VideUpdateApiDump as soon as the plugin loads, so the Roblox API dump
-- can be refreshed without first triggering a completion.
if vim.g.loaded_vide_autocomplete then
    return
end
vim.g.loaded_vide_autocomplete = true

vim.api.nvim_create_user_command("VideUpdateApiDump", function()
    require("vide.data").update({ notify = true })
end, { desc = "Download/refresh the Roblox API dump used by Vide autocomplete" })
