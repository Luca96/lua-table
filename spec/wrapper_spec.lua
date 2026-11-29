local T = require "luatable"
local h = require "helpers"

-- true when this runtime honours __len on tables (5.2+, LuaJIT built with 5.2 compat)
local LEN_ON_TABLES = #setmetatable({}, { __len = function() return 1 end }) == 1
local IS_JIT = type(jit) == "table"

-- the runtime's wrapper backends (see the wrappers section of src/luatable.lua)
local TABLE_BACKEND    = LEN_ON_TABLES                    -- table wrapper, # works
local USERDATA_BACKEND = not LEN_ON_TABLES and newproxy   -- newproxy userdata
local FALLBACK_BACKEND = not LEN_ON_TABLES and newproxy   -- reachable by hiding newproxy

-- line of the statement that calls here() (for error / warning positions)
local function here()
   return debug.getinfo(2, "l").currentline
end

describe("wrapper core", function()

   describe("backend", function()
      it("matches the runtime", function()
         local expected

         if IS_JIT then
            expected = LEN_ON_TABLES and "table" or "userdata"  -- a 5.2-compat build uses tables
         elseif _VERSION == "Lua 5.1" then
            expected = "userdata"
         else
            expected = "table"
         end

         local w = T.wrap({})
         assert.are.equal(expected, type(w))
         assert.is_true(T.iswrapper(w))
      end)
   end)

   describe("wrap / unwrap / iswrapper", function()
      it("wrap returns a wrapper around the table, without copying it", function()
         local t = { 1, 2, 3 }
         local w = T.wrap(t)
         assert.is_true(T.iswrapper(w))
         assert.is_true(rawequal(T.unwrap(w), t))
      end)

      it("leaves the wrapped table without a metatable", function()
         local t = { 1 }
         T.wrap(t)
         assert.is_nil(getmetatable(t))
      end)

      it("wrapping a wrapper returns it unchanged", function()
         local w = T.wrap({})
         assert.is_true(rawequal(T.wrap(w), w))
      end)

      it("unwrap returns anything that is not a wrapper as it is", function()
         local t = {}
         assert.is_true(rawequal(T.unwrap(t), t))
         assert.are.equal(5, T.unwrap(5))
         assert.is_nil(T.unwrap(nil))
      end)

      it("w:unwrap() returns the table", function()
         local t = { 1 }
         assert.is_true(rawequal(T.wrap(t):unwrap(), t))
      end)

      it("iswrapper is false for everything else", function()
         assert.is_false(T.iswrapper({}))
         assert.is_false(T.iswrapper(nil))
         assert.is_false(T.iswrapper("x"))
         assert.is_false(T.iswrapper(5))
      end)

      it("wrap rejects a non-table", function()
         assert.error_matches(function() T.wrap(nil) end, "table%.wrap%(%)")
         assert.error_matches(function() T.wrap("x") end, "table%.wrap%(%)")
      end)
   end)

   describe("non-string keys go to the data", function()
      it("reads integer keys", function()
         local w = T.wrap({ "a", "b" })
         assert.are.equal("a", w[1])
         assert.are.equal("b", w[2])
         assert.is_nil(w[3])
      end)

      it("writes integer keys into the table", function()
         local t = { 1 }
         local w = T.wrap(t)
         w[2] = 20
         assert.are.same({ 1, 20 }, t)
      end)

      it("reads and writes boolean and table keys", function()
         local t, key = {}, {}
         local w = T.wrap(t)
         w[true] = "yes"
         w[key] = "tbl"
         assert.are.equal("yes", t[true])
         assert.are.equal("tbl", w[key])
      end)
   end)

   describe("string keys are methods", function()
      it("w.<method> is the library function", function()
         local w = T.wrap({})
         assert.are.equal(T.map, w.map)
         assert.are.equal(T.get, w.get)
      end)

      it("ismethod tells which names are methods", function()
         assert.is_true(T.ismethod("map"))
         assert.is_true(T.ismethod("unwrap"))
         assert.is_true(T.ismethod("insert"))
         assert.is_false(T.ismethod("name"))
         assert.is_false(T.ismethod("odd"))       -- operator helpers are not methods
         assert.is_false(T.ismethod("new"))       -- nor constructors
         assert.is_false(T.ismethod("ismethod"))
         assert.is_false(T.ismethod(1))
         assert.is_false(T.ismethod(nil))
      end)

      it("writing a string key raises an error that points to :set", function()
         local t = {}
         local w = T.wrap(t)
         assert.error_matches(function() w.name = "Ada" end, ":set%(")
         assert.is_nil(t.name)
      end)

      it("w:set(k, v) stores a string key and returns the wrapper", function()
         local t = {}
         local w = T.wrap(t)
         assert.is_true(rawequal(w:set("name", "Ada"), w))
         assert.are.equal("Ada", t.name)
      end)
   end)

   describe("unknown string keys", function()
      -- warnings go through the print the library caches when it is loaded,
      -- so the stub must be in place before the module is (re)loaded
      local print_stub, lib

      before_each(function()
         print_stub = stub(_G, "print")
         package.loaded.luatable = nil
         lib = require "luatable"
      end)

      after_each(function()
         lib.strict(false)
         print_stub:revert()
         package.loaded.luatable = nil
         require "luatable"
      end)

      it("read as nil, never as a library function (known issue fixed)", function()
         local w = lib.wrap({ name = "Ada" })
         assert.is_nil(w.info)
         assert.is_nil(w.sum)
         assert.is_nil(w.name)       -- data is read with :get
      end)

      it("warn, naming the key and :get", function()
         local w = lib.wrap({})
         local _ = w.name
         assert.stub(print_stub).was.called(1)
         assert.stub(print_stub).was.called_with(match.matches("name"))
         assert.stub(print_stub).was.called_with(match.matches(':get%("name"%)'))
      end)

      it("warn once per call site and key", function()
         local w = lib.wrap({})
         for _ = 1, 3 do local _ = w.name end       -- same site: one warning
         assert.stub(print_stub).was.called(1)
         local _ = w.name                           -- another line: one more
         assert.stub(print_stub).was.called(2)
         local _ = w.city                           -- another key
         assert.stub(print_stub).was.called(3)
      end)

      it("the warning points at the caller's line", function()
         local w = lib.wrap({})
         local line = here(); local _ = w.name
         assert.stub(print_stub).was.called_with(match.matches("wrapper_spec%.lua:" .. line))
      end)

      it("raise an error at the caller's line in strict mode", function()
         local w = lib.wrap({})
         lib.strict(true)
         local line
         local ok, err = pcall(function() line = here(); local _ = w.name end)
         assert.is_false(ok)
         assert.matches("wrapper_spec%.lua:" .. line .. ":", err)
         assert.matches(':get%("name"%)', err)
         assert.stub(print_stub).was_not.called()
      end)

      it("strict(false) goes back to warnings; strict returns the previous mode", function()
         assert.is_false(lib.strict(true))
         assert.is_true(lib.strict(false))
         local w = lib.wrap({})
         assert.is_nil(w.name)
         assert.stub(print_stub).was.called(1)
      end)

      it("method names never warn", function()
         local w = lib.wrap({})
         local _ = w.map, w.unwrap, w.len
         assert.stub(print_stub).was_not.called()
      end)
   end)

   describe("length and iteration", function()
      it("#w is the length of the table", function()
         assert.are.equal(3, #T.wrap({ 1, 2, 3 }))
      end)

      it("len works on wrappers and plain tables", function()
         assert.are.equal(2, T.wrap({ 1, 2 }):len())
         assert.are.equal(2, T.len(T.wrap({ 1, 2 })))
         assert.are.equal(2, T.len({ 1, 2 }))
      end)

      it("pairs / ipairs functions and methods iterate the data", function()
         local w = T.wrap({ 10, 20, x = 30 })
         local seen = {}
         for k, v in w:pairs() do seen[k] = v end
         assert.are.same({ 10, 20, x = 30 }, seen)

         seen = {}
         for k, v in T.pairs(w) do seen[k] = v end
         assert.are.same({ 10, 20, x = 30 }, seen)

         seen = {}
         for i, v in w:ipairs() do seen[i] = v end
         assert.are.same({ 10, 20 }, seen)

         seen = {}
         for i, v in T.ipairs({ 1, 2 }) do seen[i] = v end
         assert.are.same({ 1, 2 }, seen)
      end)

      -- each backend-specific test is pending where it does not apply, so skips stay visible
      local iterate_name = "plain pairs / ipairs on a wrapper iterate the data (table wrapper)"
      local loud_name = "plain pairs / ipairs / table.insert on a wrapper fail loudly (userdata wrapper)"
      local fallback_name = "falls back to table wrappers when newproxy is missing"

      if not TABLE_BACKEND then
         pending(iterate_name .. " (only where # honours __len: Lua 5.2+)")
      end

      if not USERDATA_BACKEND then
         pending(loud_name .. " (only on Lua 5.1 / LuaJIT with newproxy)")
      end

      if not FALLBACK_BACKEND then
         pending(fallback_name .. " (only on Lua 5.1 / LuaJIT with newproxy)")
      end

      if TABLE_BACKEND then
         it(iterate_name, function()
            local w = T.wrap({ 10, 20, x = 30 })
            assert.are.equal("table", type(w))
            local seen = {}
            for k, v in pairs(w) do seen[k] = v end
            assert.are.same({ 10, 20, x = 30 }, seen)
            seen = {}
            for i, v in ipairs(w) do seen[i] = v end
            assert.are.same({ 10, 20 }, seen)
         end)
      end

      if USERDATA_BACKEND then
         it(loud_name, function()
            local w = T.wrap({ 1 })
            assert.are.equal("userdata", type(w))
            assert.has_error(function() pairs(w) end)
            assert.has_error(function() ipairs(w) end)
            -- deliberate table.* call on a wrapper: this test checks that it fails
            assert.has_error(function() table.insert(w, 1) end)
         end)
      end

      if FALLBACK_BACKEND then
         it(fallback_name, function()
            local saved = newproxy
            package.loaded.luatable = nil
            _G.newproxy = nil
            local ok, lib = pcall(require, "luatable")
            _G.newproxy = saved
            package.loaded.luatable = nil
            require "luatable"
            assert.is_true(ok, lib)

            local w = lib.wrap({ 1, 2 })
            assert.are.equal("table", type(w))
            assert.is_true(lib.iswrapper(w))
            assert.are.equal(0, #w)         -- documented limitation: # ignores __len here
            assert.are.equal(2, w:len())
            assert.are.equal(1, w[1])
            assert.are.same({ 1, 2 }, lib.unwrap(w))
         end)
      end
   end)

   describe("library functions on wrappers", function()
      local is_wrapper, is_plain, plain = h.is_wrapper, h.is_plain, h.plain

      it("chain: table-returning methods return wrappers", function()
         local w = T.wrap({ 1, 2, 3, 4 })
         local r = w:accept(T.even):map(T.sqr)
         assert.is_true(is_wrapper(r))
         assert.are.same({ 4, 16 }, plain(r))
         assert.are.equal(20, r:reduce(0, T.sum))
      end)

      it("plain input gives plain output", function()
         for _, r in ipairs {
            T.map({ 1 }, T.double), T.slice({ 1 }), T.flat({ { 1 } }), T.purify({ 1 }),
            T.clone({ 1 }), T.keySet({ 1 }), T.merge({ 1 }, { 2 }), T.intersect({ 1 }, { 1 }),
         } do
            assert.is_true(is_plain(r))
         end
      end)

      it("a wrapper on either side of a binary function gives a wrapper", function()
         local w = T.wrap({ 1, 2 })
         assert.is_true(is_wrapper(T.merge({ 0 }, w)))
         assert.is_true(is_wrapper(T.negation(w, { 2 })))
         assert.is_true(is_wrapper(T.intersect({ 2 }, w)))
         assert.are.same({ 0, 1, 2 }, plain(T.merge({ 0 }, w)))
      end)

      it("single values come back raw", function()
         local w = T.wrap({ 3, 1, 2, x = 9 })
         assert.are.equal(3, w:max())
         assert.are.equal(1, w:min())
         assert.are.equal(2, w:avg())
         assert.are.equal(2, w:find(1))
         assert.is_true(w:has(2))
         assert.is_true(w:all(T.positive))
         assert.is_false(w:any(T.negative))
         assert.is_true(w:equal({ 3, 1, 2 }))
         assert.are.equal(3, w:first())
         assert.are.equal(2, w:last())
         assert.is_false(w:empty())
         assert.are.equal(9, w:get("x"))
         assert.is_true(w:haskey("x"))
         assert.is_false(w:haskey("map"))
         assert.are.equal(3, w:at(1))
      end)

      it("elements are never wrapped", function()
         local inner = { 1 }
         local w = T.wrap({ inner })
         assert.is_true(rawequal(inner, w:first()))
         assert.is_true(rawequal(inner, w[1]))
         assert.is_true(rawequal(inner, w:pop()))
      end)

      it("in-place methods change the data and return the same wrapper", function()
         local t = { 1, 2, 3 }
         local w = T.wrap(t)
         assert.is_true(rawequal(w, w:reverse()))
         assert.are.same({ 3, 2, 1 }, t)
         assert.is_true(rawequal(w, w:append(4)))
         assert.is_true(rawequal(w, w:push(0)))
         assert.are.same({ 0, 3, 2, 1, 4 }, t)
         assert.is_true(rawequal(w, w:shuffle()))
         assert.is_true(rawequal(w, w:eachi(function() end)))
         assert.is_true(rawequal(w, w:each(function() end)))
         assert.is_true(rawequal(w, w:clear()))
         assert.are.same({}, t)
      end)

      it("iterators walk the data", function()
         local w = T.wrap({ "a", "b", "c" })
         assert.are.same({ "a", "b", "c" }, h.collect1(w:iter()))
         assert.are.same({ "c", "b", "a" }, h.collect1(w:inverse()))
         assert.are.same({ { 1, "a" }, { 2, "b" }, { 3, "c" } }, h.collect(w:range()))
         assert.are.same({ { "a", "b" }, { "c" } }, h.collect(w:group(2)))
         assert.are.same({ { "a", "b" }, { "b", "c" } }, h.collect(w:slide(2)))
         assert.are.same({ 1, 2, 3 }, h.sorted(h.collect1(w:keys())))
         assert.are.same({ "a", "b", "c" }, h.sorted(h.collect1(w:values())))
      end)

      it("shift methods return raw values", function()
         local w = T.wrap({ 1, 2, 3, 4 })
         assert.are.same({ 1 }, { w:lshift(1) })
         assert.are.same({ 4 }, { w:rshift(1) })
         assert.are.same({ 2 }, { w:shift(-1) })
      end)

      it("recursive functions see through nested wrappers", function()
         local nested = { 1, T.wrap({ 2, T.wrap({ 3 }) }) }
         assert.are.same({ 1, 2, 3 }, plain(T.flat(nested)))
         assert.are.same({ 1, 2, 3 }, plain(T.deepflat(nested)))
         assert.is_true(T.equal(nested, { 1, 2, 3 }))
         assert.is_true(T.equal(T.wrap({ 1 }), { 1 }))
         assert.are.same({ 1, { 2, { 3 } } }, plain(T.purify(nested)))
      end)

      it("argument errors on methods point at the caller", function()
         local line
         local ok, err = pcall(function() line = here(); T.wrap({}):map(nil) end)
         assert.is_false(ok)
         assert.matches("wrapper_spec%.lua:" .. line .. ":", err)
         assert.matches("table%.map%(%)", err)
      end)

      it("init copies a wrapper init value as plain data", function()
         local t = T.init(2, T.wrap({ 0 }))
         assert.is_true(is_plain(t[1]))
         assert.are.same({ { 0 }, { 0 } }, plain(t))
      end)

      it("word counting works for words that are library names (known issue fixed)", function()
         local counts = {}
         for word in ("to sort or not to sort"):gmatch("%a+") do
            counts[word] = (counts[word] or 0) + 1
         end
         local w = T.wrap(counts)
         assert.are.equal(2, w:get("sort"))
         assert.are.equal(2, w:get("to"))
         assert.are.equal(10, w:get("max", 10))   -- `x or default` style still works
      end)
   end)

   describe("standard table functions called on a wrapper", function()
      -- deliberate table.* calls on wrappers: these tests document what each runtime does
      -- with them (specs otherwise never call table.* on a wrapper)
      local IS_52 = not IS_JIT and _VERSION == "Lua 5.2"
      local METAMETHOD_TABLE_LIB = TABLE_BACKEND and not IS_JIT and not IS_52   -- 5.3+

      local modern_name = "table.insert / table.concat / table.remove act on the data (Lua 5.3+)"
      local bug_name = "table.insert(w, x) reaches the data on Lua 5.2"

      if METAMETHOD_TABLE_LIB then
         it(modern_name, function()
            local t = { 1, 2 }
            local w = T.wrap(t)
            table.insert(w, 3)
            assert.are.same({ 1, 2, 3 }, t)
            assert.are.equal("1,2,3", table.concat(w, ","))
            assert.are.equal(3, table.remove(w))
            assert.are.same({ 1, 2 }, t)
         end)
      else
         pending(modern_name)
      end

      -- known issue (README): 5.2's table.insert reads the length through __len but
      -- writes with rawset, so x lands in the wrapper; no metamethod can intercept that
      if IS_52 then
         it(bug_name .. " #knownbug", function()
            local t = { 1 }
            table.insert(T.wrap(t), 2)
            assert.are.same({ 1, 2 }, t)
         end)
      else
         pending(bug_name .. " (only on Lua 5.2)")
      end
   end)

   describe("standard table functions as methods", function()
      it("insert / remove / concat / sort / unpack act on the data", function()
         local t = { 3, 1, 2 }
         local w = T.wrap(t)
         w:insert(4)
         assert.are.same({ 3, 1, 2, 4 }, t)
         w:sort()
         assert.are.same({ 1, 2, 3, 4 }, t)
         assert.are.equal("1,2,3,4", w:concat(","))
         assert.are.equal(4, w:remove())
         assert.are.same({ 1, 2, 3 }, { w:unpack() })
      end)
   end)
end)
