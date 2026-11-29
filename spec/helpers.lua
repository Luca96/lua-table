-----------------------------------------------------------------------------------------
-- Shared helpers for the lua-table spec files
-----------------------------------------------------------------------------------------
local T = require "luatable"

local unpack = table.unpack or unpack
local helpers = {}

local function pack(...)
   return { n = select("#", ...), ... }
end

-- Recursive copy with every wrapper replaced by (a copy of) its data and every
-- metatable dropped. Wrappers carry __eq = table.equal (a flattening compare) and
-- may be userdata, so structural assertions must compare plain copies.
function helpers.plain(v, seen)
   v = T.unwrap(v)

   if type(v) ~= "table" then
      return v
   end

   seen = seen or {}
   if seen[v] then
      return seen[v]
   end

   local copy = {}
   seen[v] = copy

   for k, x in next, v do
      copy[helpers.plain(k, seen)] = helpers.plain(x, seen)
   end

   return copy
end

-- Drain an iterator into a list of tuples: { {a, b}, {c, d}, ... }.
-- A safety limit stops runaway iterators from hanging the suite.
function helpers.collect(iter, limit)
   limit = limit or 1000
   local out = {}

   while true do
      local values = pack(iter())

      if values[1] == nil then
         return out
      end

      out[#out + 1] = { unpack(values, 1, values.n) }
      assert(#out <= limit, "iterator did not terminate after " .. limit .. " steps")
   end
end

-- Drain an iterator, keeping only the first value of each step.
function helpers.collect1(iter, limit)
   local out = {}

   for i, tuple in ipairs(helpers.collect(iter, limit)) do
      out[i] = tuple[1]
   end

   return out
end

-- True when x is a wrapper (so it supports x:method()).
function helpers.is_wrapper(x)
   return T.iswrapper(x)
end

-- True when t is a table without a metatable (and so not a wrapper).
function helpers.is_plain(t)
   return type(t) == "table" and getmetatable(t) == nil
end

-- Wrap a luassert spy in a real function: spies are callable tables, and the
-- library rejects callbacks whose type() is not "function".
function helpers.fn(s)
   return function(...) return s(...) end
end

-- Keys of t in `pairs` order, as one string (to compare iteration orders).
local function key_order(t)
   local keys = {}

   for k in next, t do
      keys[#keys + 1] = tostring(k)
   end

   return table.concat(keys, ",")
end

-- Copy of t (keys in the given order) inside a hash part grown by n placeholder keys.
-- The placeholders are removed afterwards: deleting keys never shrinks a table, so the
-- copy keeps the bigger hash part. (A constructor with nil fields would presize on
-- PUC Lua but not on LuaJIT.)
local function copy_presized(t, keys, n)
   local copy, placeholders = {}, {}

   for i = 1, n do
      placeholders[i] = {}
      copy[placeholders[i]] = true
   end

   for i = 1, #keys do
      copy[keys[i]] = t[keys[i]]
   end

   for i = 1, n do
      copy[placeholders[i]] = nil
   end

   return copy
end

-- Shallow copy of t with the same content but a different `pairs` order. A key's slot
-- depends on the hash-part size (and on insertion order when keys collide), so this
-- tries growing hash parts, inserting forwards and backwards, until the order
-- differs. Fails if none does (use several varied keys so that is practically impossible).
function helpers.reordered(t)
   local keys = {}

   for k in next, t do
      keys[#keys + 1] = k
   end

   local want = key_order(t)

   local backwards_keys = {}

   for i = 1, #keys do
      backwards_keys[i] = keys[#keys - i + 1]
   end

   for size = 0, 10 do
      for _, order in ipairs({ backwards_keys, keys }) do
         local copy = copy_presized(t, order, 2 ^ size)

         if key_order(copy) ~= want then
            return copy
         end
      end
   end

   error("reordered(): could not change the pairs order", 2)
end

-- Plain, sorted copy of a list; for results that follow the unspecified `pairs` order.
function helpers.sorted(list)
   local copy = {}

   for i, v in ipairs(helpers.plain(list)) do
      copy[i] = v
   end

   table.sort(copy, function(a, b)
      if type(a) == type(b) and (type(a) == "number" or type(a) == "string") then
         return a < b
      end
      return tostring(a) < tostring(b)
   end)

   return copy
end

return helpers
