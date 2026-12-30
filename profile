#------------------------------------------------------------------------------------
# Common Alias
#------------------------------------------------------------------------------------
alias ll='ls -alrt'
alias h='history 1'
alias gotrash='cd ~/.Trash'
alias pd='pushd `pwd`'
alias profile='. ~/.zprofile'
alias vprofile='vi ~/.zprofile'

#------------------------------------------------------------------------------------
# ARD 
#------------------------------------------------------------------------------------
alias ardremote='sudo /System/Library/CoreServices/RemoteManagement/ARDAgent.app/Contents/Resources/kickstart' # -activate or -deactivate
alias ardremoterestart='ardremote -deactivate;ardremote -activate'

#------------------------------------------------------------------------------------
# Path Alias
#------------------------------------------------------------------------------------
alias proj='cd ~/Projects'
alias gocron='cd ~/cron'
alias cronl='crontab -l'
alias crone='crontab -e'
