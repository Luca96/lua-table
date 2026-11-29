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

describe("install()", function()
   -- install() changes the global table: save it, and restore it after each test.
   -- Warnings go through the print the library caches when it is loaded.
   local saved, saved_mt, print_stub, lib

   before_each(function()
      saved = {}
      for k, v in pairs(table) do saved[k] = v end
      saved_mt = getmetatable(table)
      setmetatable(table, nil)

      print_stub = stub(_G, "print")
      package.loaded.luatable = nil
      lib = require "luatable"
   end)

   after_each(function()
      print_stub:revert()

      for k in pairs(table) do
         if saved[k] == nil then table[k] = nil end
      end
      for k, v in pairs(saved) do table[k] = v end
      setmetatable(table, saved_mt)

      package.loaded.luatable = nil
   end)

   it("copies the module's functions into the global table and returns the module", function()
      assert.is_true(rawequal(lib.install(), lib))
      assert.are.equal(lib.map, table.map)
      assert.are.equal(lib.wrap, table.wrap)
      assert.are.equal(lib.double, table.double)
      assert.is_nil(rawget(table, "install"))
      assert.are.same({ 2, 4 }, table.map({ 1, 2 }, table.double))
   end)

   it("keeps the standard functions and warns about nothing on a clean table", function()
      local insert, concat = table.insert, table.concat
      lib.install()
      assert.are.equal(insert, table.insert)
      assert.are.equal(concat, table.concat)
      assert.stub(print_stub).was_not.called()
   end)

   it("skips names the global table already has, with one warning each", function()
      local mine = function() end
      table.map = mine
      table.flat = 42
      lib.install()
      assert.are.equal(mine, table.map)
      assert.are.equal(42, table.flat)
      assert.are.equal(lib.accept, table.accept)
      assert.stub(print_stub).was.called(2)
      assert.stub(print_stub).was.called_with(match.matches("table%.install%(%).*'map'"))
      assert.stub(print_stub).was.called_with(match.matches("table%.install%(%).*'flat'"))
   end)

   it("is idempotent: a second call warns about nothing", function()
      lib.install()
      lib.install()
      assert.stub(print_stub).was_not.called()
   end)

   it("makes the global table callable when it has no metatable", function()
      lib.install()
      local w = table { 1, 2 }
      assert.is_true(lib.iswrapper(w))
      assert.are.same({ 1, 2 }, lib.unwrap(w))
   end)

   it("leaves an existing metatable alone, with a warning", function()
      local mt = {}
      setmetatable(table, mt)
      lib.install()
      assert.are.equal(mt, getmetatable(table))
      assert.is_nil(mt.__call)
      assert.stub(print_stub).was.called(1)
      assert.stub(print_stub).was.called_with(match.matches("table%.install%(%).*metatable"))
   end)
end)
