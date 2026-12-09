-- Custom filetype detection

vim.filetype.add {
  pattern = {
    ['.*%.html'] = {
      function(path)
        local angular_config = vim.fs.find('angular.json', {
          upward = true,
          path = vim.fs.dirname(path),
        })[1]

        if angular_config then return 'htmlangular' end

        return 'html'
      end,
      { priority = 10 },
    },
  },
}
