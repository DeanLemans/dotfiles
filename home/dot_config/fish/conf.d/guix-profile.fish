# guix: fish ignores /etc/profile (system PATH ETC) + ~/.profile (guix home).
# load both on login w/ fenv, same as guix homes own fish service
if status is-login; and test -d /run/current-system; and not set -q __fish_guix_profile_loaded
    set -g __fish_guix_profile_loaded 1
    set -p fish_function_path ~/.guix-home/profile/share/fish/functions
    fenv source /etc/profile
    fenv source ~/.profile
    set -e fish_function_path[1]
end
