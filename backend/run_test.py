import httpx, uuid, sys

BASE = "http://localhost:8000"
results = []

def test(name, status, detail=""):
    mark = "PASS" if status else "FAIL"
    results.append(f"[{mark}] {name}: {detail}")

# 1. Health
r = httpx.get(f"{BASE}/")
test("Root", r.status_code == 200, f"{r.status_code} {r.json()['status']}")

# 2. Signup
email = f"stu_{uuid.uuid4().hex[:6]}@t.com"
r = httpx.post(f"{BASE}/auth/signup", json={"name":"Test","email":email,"password":"test123"})
if r.status_code == 200:
    data = r.json()
    token = data["token"]
    test("Signup", True, f"token={token[:20]}...")
else:
    test("Signup", False, f"{r.status_code} {r.text[:50]}")
    sys.exit(1)

headers = {"Authorization": f"Bearer {token}"}

# 3. Quiz
r = httpx.get(f"{BASE}/quiz/baseline", headers=headers)
test("Baseline Quiz", r.status_code == 200, f"{len(r.json()['questions'])} questions")

# 4. DNA
r = httpx.get(f"{BASE}/dna/profile", headers=headers)
d = r.json()
test("DNA Profile", r.status_code == 200, f"{len(d['misconceptions'])} misconceptions, {len(d['forgetting_curve'])} forgetting points")

# 5. Dream Exam
r = httpx.get(f"{BASE}/dream-exam/generate", headers=headers)
test("Dream Exam", r.status_code == 200, f"{len(r.json()['questions'])} questions")

# 6. Coach
r = httpx.post(f"{BASE}/coach/plan", headers=headers, json={"available_minutes": 45})
test("Coach Plan", r.status_code == 200, "plan generated")

# 7. Dashboard
r = httpx.get(f"{BASE}/dashboard/class-analytics", headers=headers)
d2 = r.json()
test("Dashboard", r.status_code == 200, f"{d2['total_students']} students, avg {d2['average_score']:.0%}")

# 8. Health check
r = httpx.get(f"{BASE}/health")
test("Health", r.status_code == 200, r.json()["status"])

print("="*55)
print("MINDRION BACKEND - ALL ENDPOINTS TEST")
print("="*55)
for r in results:
    print(r)
print("="*55)
passed = sum(1 for r in results if r.startswith("[PASS]"))
total = len(results)
print(f"\nResult: {passed}/{total} tests passed")
if passed == total:
    print("All API endpoints are working correctly!")