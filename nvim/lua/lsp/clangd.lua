vim.api.nvim_create_user_command("ClangdFormatSetup", function()
    local format_file = vim.fs.joinpath(vim.fn.getcwd(), ".clang-format")

    if vim.fn.filereadable(format_file) == 1 then
        vim.notify(
            format_file .. " already exists; leaving it unchanged",
            vim.log.levels.WARN
        )
        return
    end

    local style = {
        "BasedOnStyle: LLVM",
        "IndentWidth: 4",
        "TabWidth: 4",
        "UseTab: Never",
        "ColumnLimit: 80",
        "BreakBeforeBraces: Custom",
        "BraceWrapping:",
        "  AfterFunction: true",
        "  AfterControlStatement: Never",
        "AllowShortFunctionsOnASingleLine: None",
    }

    if vim.fn.writefile(style, format_file) ~= 0 then
        vim.notify("Failed to create " .. format_file, vim.log.levels.ERROR)
        return
    end

    vim.notify("Created " .. format_file, vim.log.levels.INFO)
end, {
    desc = "Create .clang-format in the current directory",
})

-- Configure clangd server: GNU as fallback style
vim.lsp.config("clangd", {
    cmd = { "clangd", "--fallback-style=GNU" },
    filetypes = { "c", "c.doxygen", "cpp", "cpp.doxygen", "objc", "objcpp", "cuda" },
    root_dir = function(bufnr, on_dir)
        local root = vim.fs.root(bufnr, ".git")
        if root then
            on_dir(root)
        end
    end,
    single_file_support = true,
    capabilities = {
        textDocument = {
            completion = {
                editsNearCursor = true,
            },
        },
        offsetEncoding = { 'utf-8', 'utf-16' },
    },
})