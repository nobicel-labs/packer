## register rodova repository

```
vim /etc/pacman.conf
```

```
[corest]
SigLevel = Required DatabaseOptional
Server = https://packer.radova.org/pacbel/$arch
Include = /etc/pacman.d/corest

[auxile]
SigLevel = Required DatabaseOptional
Server = https://packer.radova.org/pacbel/$arch
Include = /etc/pacman.d/auxile
```

## register rodova corest mirror

```
vim /etc/pacman.d/corest
```

```
Server = https://geo.mirror.pkgbuild.com/core/os/$arch
Server = https://mirror.rackspace.com/archlinux/core/os/$arch
Server = https://mirrors.kernel.org/archlinux/core/os/$arch
Server = https://arch.mirror.constant.com/core/os/$arch
Server = https://mirror.sg.leaseweb.net/archlinux/core/os/$arch
Server = https://archlinux.mailtunnel.eu/core/os/$arch
Server = https://mirror.osbeck.com/archlinux/core/os/$arch
Server = https://mirror.f4st.host/archlinux/core/os/$arch
Server = https://mirror.lty.me/archlinux/core/os/$arch
Server = https://mirror.hackingandmacking.com/archlinux/core/os/$arch
Server = https://mirror.23m.com/archlinux/core/os/$arch
Server = https://archlinux.za.mirror.pkgbuild.com/core/os/$arch
```

## register rodova auxile mirror
```
vim /etc/pacman.d/auxile
```

```
Server = https://geo.mirror.pkgbuild.com/extra/os/$arch
Server = https://mirror.rackspace.com/archlinux/extra/os/$arch
Server = https://mirrors.kernel.org/archlinux/extra/os/$arch
Server = https://arch.mirror.constant.com/extra/os/$arch
Server = https://mirror.sg.leaseweb.net/archlinux/extra/os/$arch
Server = https://archlinux.mailtunnel.eu/extra/os/$arch
Server = https://mirror.osbeck.com/archlinux/extra/os/$arch
Server = https://mirror.f4st.host/archlinux/extra/os/$arch
Server = https://mirror.lty.me/archlinux/extra/os/$arch
Server = https://mirror.hackingandmacking.com/archlinux/extra/os/$arch
Server = https://mirror.23m.com/archlinux/extra/os/$arch
Server = https://archlinux.za.mirror.pkgbuild.com/extra/os/$arch
```


## Testing Method

```
sudo pacman -Syy
```


```
sudo pacman -Syu
```


```
sudo pacman -S <package>
```