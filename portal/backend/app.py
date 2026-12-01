import os
from datetime import datetime

import requests
from flask import Flask, request, jsonify
from flask_sqlalchemy import SQLAlchemy

app = Flask(__name__)

database_url = os.environ.get("DATABASE_URL")
if not database_url:
    db_user = os.environ.get("DB_USER", "portal_user")
    db_password = os.environ.get("DB_PASSWORD", "changeme")
    db_host = os.environ.get("DB_HOST", "db")
    db_name = os.environ.get("DB_NAME", "portal")
    database_url = f"mysql+pymysql://{db_user}:{db_password}@{db_host}/{db_name}"

app.config["SQLALCHEMY_DATABASE_URI"] = database_url
app.config["SQLALCHEMY_TRACK_MODIFICATIONS"] = False

db = SQLAlchemy(app)

# Set by Terraform to the employee-lifecycle Lambda's API Gateway URL
# (see outputs.tf: employee_lifecycle_api_url). This is the one call this
# portal makes outward - everything else (Cognito, Guacamole, DynamoDB
# audit log) happens inside that Lambda, not here.
EMPLOYEE_LIFECYCLE_API_URL = os.environ.get("EMPLOYEE_LIFECYCLE_API_URL", "")

JOB_ROLES = ["engineering", "finance", "hr"]


class Employee(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    name = db.Column(db.String(120), nullable=False)
    department = db.Column(db.String(80), nullable=False)
    job_role = db.Column(db.String(40), nullable=True)
    status = db.Column(db.String(20), nullable=False, default="active")


class SoftwareRequest(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    employee_id = db.Column(db.Integer, db.ForeignKey("employee.id"), nullable=False)
    software_name = db.Column(db.String(120), nullable=False)
    status = db.Column(db.String(20), nullable=False, default="pending")
    created_at = db.Column(db.DateTime, default=datetime.utcnow)


class PasswordResetRequest(db.Model):
    id = db.Column(db.Integer, primary_key=True)
    employee_id = db.Column(db.Integer, db.ForeignKey("employee.id"), nullable=False)
    status = db.Column(db.String(20), nullable=False, default="pending")
    created_at = db.Column(db.DateTime, default=datetime.utcnow)


DEPARTMENT_RESOURCES = {
    "Engineering": ["GitHub", "AWS Console (dev)", "CI/CD Dashboard"],
    "Finance": ["Expense Portal", "Budget Tool"],
    "HR": ["Employee Records", "Payroll Portal"],
}


@app.route("/api/health")
def health():
    return jsonify({"status": "ok"})


@app.route("/api/employees/<int:employee_id>/resources")
def get_resources(employee_id):
    employee = Employee.query.get(employee_id)
    if not employee:
        return jsonify({"error": "employee not found"}), 404
    resources = DEPARTMENT_RESOURCES.get(employee.department, [])
    return jsonify({"employee": employee.name, "department": employee.department,
                     "resources": resources, "status": employee.status})


@app.route("/api/employees")
def list_employees():
    employees = Employee.query.order_by(Employee.id).all()
    return jsonify([
        {"id": e.id, "name": e.name, "department": e.department,
         "job_role": e.job_role, "status": e.status}
        for e in employees
    ])


# --- HR onboarding/offboarding (REQ-NCA-FlavorB-01: triggered via the portal) ---

@app.route("/api/onboard", methods=["POST"])
def onboard():
    data = request.get_json() or {}
    name = data.get("name")
    department = data.get("department")
    job_role = data.get("job_role")
    if not name or not department or job_role not in JOB_ROLES:
        return jsonify({"error": "name, department and a valid job_role are required"}), 400

    employee = Employee(name=name, department=department, job_role=job_role, status="pending")
    db.session.add(employee)
    db.session.commit()

    lambda_result = _call_employee_lifecycle("onboard", str(employee.id), job_role,
                                              name=name, department=department)
    if lambda_result.get("ok"):
        employee.status = "active"
        db.session.commit()
    return jsonify({"employee_id": employee.id, "status": employee.status,
                     "lifecycle": lambda_result}), 201


@app.route("/api/offboard", methods=["POST"])
def offboard():
    data = request.get_json() or {}
    employee_id = data.get("employee_id")
    employee = Employee.query.get(employee_id) if employee_id else None
    if not employee:
        return jsonify({"error": "employee not found"}), 404

    lambda_result = _call_employee_lifecycle("offboard", str(employee.id), employee.job_role)
    if lambda_result.get("ok"):
        employee.status = "offboarded"
        db.session.commit()
    return jsonify({"employee_id": employee.id, "status": employee.status,
                     "lifecycle": lambda_result})


def _call_employee_lifecycle(action, employee_id, job_role, name=None, department=None):
    if not EMPLOYEE_LIFECYCLE_API_URL:
        return {"ok": False, "error": "EMPLOYEE_LIFECYCLE_API_URL not configured"}
    try:
        resp = requests.post(
            EMPLOYEE_LIFECYCLE_API_URL,
            json={"action": action, "employee_id": employee_id, "job_role": job_role,
                  "name": name, "department": department},
            timeout=10,
        )
        return {"ok": resp.ok, "status_code": resp.status_code, "body": resp.json()}
    except requests.RequestException as exc:
        return {"ok": False, "error": str(exc)}


@app.route("/api/software-requests", methods=["GET", "POST"])
def software_requests():
    if request.method == "POST":
        data = request.get_json()
        req = SoftwareRequest(employee_id=data["employee_id"], software_name=data["software_name"])
        db.session.add(req)
        db.session.commit()
        return jsonify({"id": req.id, "status": req.status}), 201

    employee_id = request.args.get("employee_id", type=int)
    query = SoftwareRequest.query
    if employee_id:
        query = query.filter_by(employee_id=employee_id)
    results = query.order_by(SoftwareRequest.created_at.desc()).all()
    return jsonify([
        {"id": r.id, "employee_id": r.employee_id, "software_name": r.software_name,
         "status": r.status, "created_at": r.created_at.isoformat()}
        for r in results
    ])


@app.route("/api/password-reset", methods=["GET", "POST"])
def password_reset():
    if request.method == "POST":
        data = request.get_json()
        req = PasswordResetRequest(employee_id=data["employee_id"])
        db.session.add(req)
        db.session.commit()
        return jsonify({"id": req.id, "status": req.status}), 201

    employee_id = request.args.get("employee_id", type=int)
    query = PasswordResetRequest.query
    if employee_id:
        query = query.filter_by(employee_id=employee_id)
    results = query.order_by(PasswordResetRequest.created_at.desc()).all()
    return jsonify([
        {"id": r.id, "employee_id": r.employee_id, "status": r.status,
         "created_at": r.created_at.isoformat()}
        for r in results
    ])


def seed_data():
    # No fake/demo employees seeded - every row in this table should
    # correspond to a real onboarding that actually went through Cognito
    # and Guacamole, so the Employees list never shows an account that
    # can't actually be offboarded or logged into.
    db.create_all()


if __name__ == "__main__":
    with app.app_context():
        seed_data()
    app.run(host="0.0.0.0", port=5000)
