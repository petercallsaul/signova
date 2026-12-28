POSTER TOOLS
They read the test results and write them into the poster. Claude runs them after the tests, or you do:
open a Command Prompt in this folder and type the lines that start with py.

Once per PC
    py -m pip install --user numpy matplotlib pillow python-pptx av

1. Response times from the video
    py read_times.py "video.mp4"
    Look at times\first_frame.png and choose two boxes: around the hand, and around the word on the phone.
    A box is left,top,width,height, each between 0 and 1.
    py read_times.py "video.mp4" --glove 0.05,0.05,0.50,0.95 --phone 0.65,0.20,0.24,0.70
    Look at every picture in the folder times. If a moment is wrong, correct it in times.csv.
    A word with a note counts as not clear. Remove the note after you have corrected the word.

2. What you measured by hand, in measurements.json (null = not measured)
    "filmed_trials": "times/times.csv"
    "weight":   {"glove": g, "forearm": g, "straps": g, "whole": g, "scale": what the scale can resolve, in g}
    "cloud":    {"online": [saved, sent], "offline": [saved, sent]}
    "unwanted": {"words": how many, "minutes": how long}
    "mistake":  "One sentence: the most common mistake of the glove, and why."

3. Collect all results
    py poster_facts.py --kit "..\..\glove software\model\knn" --typed measurements.json --out facts.json

4. Write the poster
    py make_poster.py Signova_poster.pptx facts.json
    A yellow mark is a number that is not measured yet. An orange sentence is true only after its test.
    A line that starts with REWRITE names sentences that do not fit your results: change them by hand.
    If you changed the poster in PowerPoint, type the numbers there instead: this makes a new file.
