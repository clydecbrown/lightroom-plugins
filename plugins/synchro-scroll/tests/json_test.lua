local t = require "lrtest"
local Json = require "Json"

t.test("encodes scalars, arrays and objects with sorted keys", function()
  t.eq(Json.encode({ b = 1, a = "x", c = { 1, 2 }, d = true }), '{"a":"x","b":1,"c":[1,2],"d":true}')
end)

t.test("encodes an empty table as an array and escapes strings", function()
  t.eq(Json.encode({}), "[]")
  t.eq(Json.encode("a\"b\\c\n\1"), '"a\\"b\\\\c\\n\\u0001"')
end)

t.test("decodes what it encodes", function()
  local v = Json.decode('{"t":"snap","n":-1.5e1,"ids":["a","b"],"x":null,"ok":false,"s":"\\u00e9\\n"}')
  t.eq(v.t, "snap")
  t.eq(v.n, -15)
  t.eq(#v.ids, 2)
  t.eq(v.ok, false)
  t.eq(v.x, nil)
  t.eq(v.s, "\195\169\n")
end)

t.test("decode refuses garbage with nil and a message", function()
  local v, err = Json.decode("{nope")
  t.eq(v, nil)
  t.ok(type(err) == "string")
  t.eq((Json.decode('{"a":1} trailing')), nil)
  t.eq((Json.decode("")), nil)
end)

t.done()
