class kde_minimal::install{
  case $operatingsystem {
    'Debian': {
      package { ['kde-plasma-desktop', 'kwin-x11', 'systemsettings', 'sddm', 'xserver-xorg', 'xinit', 'kate', 'kde-spectacle', 'qtcurve']:
        ensure => 'installed',
      }
    }
  }
}
