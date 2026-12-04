import json, sys, re
idx = json.load(open(sys.argv[1]))
for pat in sys.argv[2:]:
    print("##", pat)
    n=0
    for fid, v in idx.items():
        if re.search(pat, v["desc"], re.I):
            print(fid, "|", v["desc"][:95], "|", v.get("kcal"), v.get("p"), v.get("kh"), v.get("f"), v.get("koff",""))
            n+=1
            if n>25: break
