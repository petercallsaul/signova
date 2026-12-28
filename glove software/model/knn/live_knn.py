"""Live 3-NN on the laptop from the glove's stream (its normal firmware, or MODE_COLLECT).
It uses the same rules as the glove in MODE_KNN, and prints every decision with its numbers.

    py live_knn.py --port COM5 --dataset dataset.csv
"""
import argparse

import serial

from signova_knn import K, REST, Window, auto_reject, inputs, knn_predict, load_dataset, readings


def main():
    ap = argparse.ArgumentParser(description="Live Signova 3-NN on the laptop.")
    ap.add_argument("--port", required=True, help="COM port of the glove, e.g. COM5")
    ap.add_argument("--dataset", default="dataset.csv")
    ap.add_argument("--k", type=int, default=K)
    ap.add_argument("--reject", default="auto", help="'auto', a number, or 'none'")
    args = ap.parse_args()

    rows = load_dataset(args.dataset)
    X = [r["z"] for r in rows]
    y = [r["sign"] for r in rows]
    reject = None if args.reject == "none" else auto_reject(X, y) if args.reject == "auto" else float(args.reject)
    print(f"{len(rows)} stored samples, k = {args.k}, unsure limit {reject}. Make a sign and hold it still.")

    port = serial.Serial(args.port, 115200, timeout=0.5)
    w = Window()
    try:
        for r in readings(port):
            x = w.push_and_decide(r)
            if x is None:
                continue
            sign, votes, d0, nn = knn_predict(inputs(x), X, y, args.k, reject)
            near = ", ".join(f"{rows[i]['sign']} {rows[i]['wearer']}#{rows[i]['attempt']}" for i in nn)
            if sign is None:
                print(f"unsure       nearest {d0:.3f} > limit {reject:.3f}   ({near})")
            elif sign == REST:
                print(f"(rest)       {votes}/{args.k}  nearest {d0:.3f}")
            else:
                print(f"{sign:<12} {votes}/{args.k}  nearest {d0:.3f}   ({near})")
    except KeyboardInterrupt:
        pass
    except RuntimeError as e:
        print(e)
    finally:
        port.close()


if __name__ == "__main__":
    main()
