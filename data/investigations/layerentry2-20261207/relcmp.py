import csv, sys
def load(p):
    r = list(csv.DictReader(open(p)))
    return r
for p in sys.argv[1:]:
    R = load(p)
    print('==', p.split('/')[-1], 'releases', len(R), 'spk>0', sum(int(x['spk']) > 0 for x in R), 'selfX>0', sum(int(x['selfXMax']) > 0 for x in R), 'inside>0', sum(int(x['inside']) > 0 for x in R))
    for x in sorted(R, key=lambda x: (-int(x['spk']), -int(x['selfXMax'])))[:8]:
        if int(x['spk']) == 0 and int(x['selfXMax']) == 0: break
        print(f"  {x['family']}-{x['motion']}-{x['dir']}-g{x['g']}-d{x['D']}-f{x['frac']} reason {x['reason']} spk {x['spk']} pk {x['spkpk']} selfX {x['selfXMax']} inside {x['inside']} depth {x['depth_mm']} jerk {x['jerkMax_mm']} move {x['moveMax_mm']} retreated_s {x['retreated_s']}")
