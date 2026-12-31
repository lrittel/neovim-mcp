local discounts = require("discounts")

local Cart = {}
Cart.__index = Cart

function Cart.new()
  return setmetatable({ items = {} }, Cart)
end

function Cart:add(name, price, quantity)
  table.insert(self.items, { name = name, price = price, quantity = quantity or 1 })
end

function Cart:subtotal()
  local sum = 0
  for _, item in ipairs(self.items) do
    sum = sum + item.price * item.quantity
  end
  return sum
end

function Cart:total(code)
  local sum = self:subtotal()
  local reduced = discounts.apply(sum, code)
  if sum > 100 then
    reduced = discounts.apply(reduced, code)
  end
  return reduced
end

return Cart
