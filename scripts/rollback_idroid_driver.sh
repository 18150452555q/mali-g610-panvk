#!/system/bin/sh
# Roll back everything the module did: put iDroid's own driver back and set the GPU driver
# mode to AUTO. Independent of the module directory (uses the persist copy).
#
# usage: su -c 'sh rollback_idroid_driver.sh'
exec "$(dirname "$0")/install_working_driver.sh" --rollback
