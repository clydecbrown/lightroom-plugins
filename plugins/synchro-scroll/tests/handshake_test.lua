local t = require "lrtest"
local Handshake = require "Handshake"
local Json = require "Json"

t.test("a token is 32 hex characters from 16 random bytes; a short read gives none", function()
  local tok = Handshake.new_token(function(n) return string.rep("\255", n) end)
  t.eq(tok, string.rep("ff", 16))
  t.eq(Handshake.new_token(function() return "abc" end), nil)
  t.eq(Handshake.new_token(function() return nil end), nil)
  local a = Handshake.new_token(function(n) return string.rep("\1", n) end)
  t.eq(#a, 32)
end)

t.test("only the exact hello with our token is accepted", function()
  local tok = string.rep("ab", 16)
  t.eq(Handshake.accepts(tok, Json.encode { t = "hello", token = tok }), true)
  t.eq(Handshake.accepts(tok, Json.encode { t = "hello", token = "other" }), false)
  t.eq(Handshake.accepts(tok, Json.encode { t = "hello" }), false)
  t.eq(Handshake.accepts(tok, Json.encode { t = "snap", token = tok }), false)
  t.eq(Handshake.accepts(tok, Json.encode { token = tok }), false)
  t.eq(Handshake.accepts(tok, Json.encode { t = "hello", token = 5 }), false)
  t.eq(Handshake.accepts(tok, "not json"), false)
  t.eq(Handshake.accepts(tok, "[1]"), false)
  t.eq(Handshake.accepts(tok, nil), false)
end)

t.test("an empty or missing expected token never matches", function()
  t.eq(Handshake.accepts("", Json.encode { t = "hello", token = "" }), false)
  t.eq(Handshake.accepts(nil, Json.encode { t = "hello" }), false)
end)

t.done()
