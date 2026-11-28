local T = require "luatable"

-- `table` below is Lua's global table library, not the module
describe("module", function()

   it("is not the global table", function()
      assert.is_false(rawequal(T, table))
   end)

   it("require adds none of its functions to the global table", function()
      package.loaded.luatable = nil
      local lib = require "luatable"

      for k, v in pairs(lib) do
         assert.is_false(rawequal(rawget(table, k), v), "global table." .. tostring(k) .. " was patched")
      end
   end)

   it("require does not make the global table callable", function()
      package.loaded.luatable = nil
      require "luatable"

      local mt = getmetatable(table)
      assert.is_true(mt == nil or mt.__call == nil)
   end)

   it("falls back to the standard table library", function()
      assert.are.equal(table.insert, T.insert)
      assert.are.equal(table.concat, T.concat)
      assert.are.equal(table.sort, T.sort)
      assert.are.equal(table.remove, T.remove)
   end)
end)
