import sys

path = sys.argv[1]
text = open(path).read()
needle = '"/etc/init.usb.configfs.cfg",'
if '/vendor/etc/init.hw.cfg' in text:
    print('init.cfg: import already present')
elif needle in text:
    text = text.replace(needle, needle + ' "/vendor/etc/init.hw.cfg",', 1)
    open(path, 'w').write(text)
    print('init.cfg: import added')
else:
    print('init.cfg: anchor not found, left unchanged')