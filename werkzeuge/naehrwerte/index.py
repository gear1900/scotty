import csv, sys, json
d = sys.argv[1]
foods = {r["fdc_id"]: r["description"] for r in csv.DictReader(open(d+"/food.csv"))}
want = {"1008":"kcal","1003":"p","1005":"kh","1004":"f","1057":"koff"}
vals = {}
for r in csv.DictReader(open(d+"/food_nutrient.csv")):
    k = want.get(r["nutrient_id"])
    if k: vals.setdefault(r["fdc_id"], {})[k] = float(r["amount"])
out = {fid: dict(desc=desc, **vals.get(fid, {})) for fid, desc in foods.items()}
json.dump(out, open(sys.argv[2], "w"))
print(len(out))
