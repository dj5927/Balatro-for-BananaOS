-- In the split canvas the stock pointer-tilt shader uses screen-space
-- coordinates inconsistent with the translated card panel. Keep card
-- shaders (dissolves, editions and shadows), only disable their vertex tilt.
local C = {}
function C.install()
    local draw_card, draw_shader = Card.draw, Sprite.draw_shader
    local active
    function Card:draw(...)
        local prev = active
        active = self
        local result = draw_card(self, ...)
        active = prev
        return result
    end
    function Sprite:draw_shader(shader, shadow, sends, no_tilt, other, ...)
        if active and (other == active or self.role and self.role.draw_major == active) then
            no_tilt = true
        end
        return draw_shader(self, shader, shadow, sends, no_tilt, other, ...)
    end
end
return C
