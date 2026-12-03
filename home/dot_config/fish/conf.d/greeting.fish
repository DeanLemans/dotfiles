# fastfetch as greeting where theres no cachyos fish config (it sets the same one)
function fish_greeting
    type -q fastfetch; and fastfetch
end
