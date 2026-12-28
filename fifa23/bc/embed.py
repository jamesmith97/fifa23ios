# Writes bcx_msl.inc: the tables, the core and the kernel as one C string. Usage: embed.py <out> <file>...
import sys
with open(sys.argv[1], 'w') as o:
    for f in sys.argv[2:]:
        for l in open(f):
            o.write('    "' + l.rstrip('\n').replace('\\', '\\\\').replace('"', '\\"') + '\\n"\n')
