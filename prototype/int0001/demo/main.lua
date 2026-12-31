local Cart = require("cart")

local cart = Cart.new()
cart:add("Keyboard", 80)
cart:add("Mouse", 20, 2)

print("Subtotal:", cart:subtotal())
print("With SUMMER (25% off):", cart:total("SUMMER"))
