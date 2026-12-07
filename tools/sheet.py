import sys, glob
from PIL import Image
files = sys.argv[2:]
cols = 3
ims = [Image.open(f).convert("RGB").resize((640, 400), Image.NEAREST) for f in files]
rows = (len(ims) + cols - 1) // cols
sheet = Image.new("RGB", (cols * 644, rows * 404), (40, 40, 40))
for i, im in enumerate(ims):
    sheet.paste(im, ((i % cols) * 644, (i // cols) * 404))
sheet.save(sys.argv[1])
