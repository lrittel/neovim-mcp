local M = {}

M.codes = {
  WELCOME = 0.10,
  SUMMER = 0.25,
}

function M.rate(code)
  return M.codes[code] or 0
end

function M.apply(amount, code)
  return amount * (1 - M.rate(code))
end

return M
