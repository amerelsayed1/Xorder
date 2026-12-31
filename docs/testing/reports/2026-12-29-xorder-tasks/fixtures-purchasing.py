"""Suppliers, orders, invoices, payments and stock for the QA restaurant, through the dashboard API.
Run: source <qa>/env.sh; python3 fixtures-purchasing.py   (does nothing if supplier QA-SUP-1 exists; QA API only)"""
import json, os, urllib.request, urllib.error, datetime
API = 'http://127.0.0.1:8210/api/'
T = None
def call(m, p, b=None):
    q = urllib.request.Request(API + p, method=m, data=json.dumps(b).encode() if b is not None else None,
        headers={'Accept': 'application/json', 'Content-Type': 'application/json', **({'Authorization': 'Bearer ' + T} if T else {})})
    try: r = json.load(urllib.request.urlopen(q))
    except urllib.error.HTTPError as e: raise SystemExit('%s %s -> %s %s' % (m, p, e.code, e.read()[:400].decode()))
    return r.get('data', r) if p != 'auth/login' else r
T = call('POST', 'auth/login', {'username': 'qa-owner', 'password': os.environ['QA_PASSWORD'], 'restaurant': 'mahsoub-restaurnt'})['token']
if any(s.get('code') == 'QA-SUP-1' for s in call('GET', 'dashboard/suppliers')): raise SystemExit('already there')
day = lambda n: (datetime.date.today() - datetime.timedelta(days=n)).isoformat()
sup = [call('POST', 'dashboard/suppliers', b)['id'] for b in (
    {'code': 'QA-SUP-1', 'name_ar': 'شركة النيل لتوريد اللحوم والدواجن الطازجة', 'name_en': 'Nile Fresh Meat & Poultry Supply Company', 'phone': '+201005550101', 'email': 'nile@example.test', 'contact_name': 'أ. حسام', 'address': '١٢ شارع الهرم، الجيزة', 'payment_term_days': 30},
    {'code': 'QA-SUP-2', 'name_ar': 'خضار الدلتا', 'name_en': 'Delta Veg', 'phone': '+201005550102', 'payment_term_days': 7},
    {'code': 'QA-SUP-3', 'name_en': 'Old supplier, retired', 'phone': '+201005550103', 'is_active': False})]
item = [call('POST', 'dashboard/stock-items', b)['id'] for b in (
    {'name_ar': 'لحم ضأن مفروم طازج درجة أولى', 'name_en': 'Fresh minced lamb, first grade', 'sku': 'QA-LAMB-01', 'unit_code': 'kg'},
    {'name_ar': 'طماطم', 'name_en': 'Tomatoes', 'sku': 'QA-TOM-01', 'unit_code': 'kg'},
    {'name_en': 'Take-away box, large', 'sku': 'QA-BOX-01', 'unit_code': 'pack'})]
line = lambda i, q, c: {'stock_item_id': item[i], 'quantity_milli': q, 'unit_cost_minor': c, 'tax_rate_bp': 1400}
po = [call('POST', 'dashboard/purchase-orders', {'branch_id': b, 'supplier_id': s, 'expected_at': day(-3), 'notes': 'QA order', 'lines': l})['id'] for b, s, l in (
    (1, sup[0], [line(0, 25000, 38500), line(2, 10000, 12550)]), (1, sup[0], [line(0, 40000, 38500)]),
    (2, sup[1], [line(1, 60000, 1875)]), (1, sup[1], [line(1, 5000, 1900)]))]
for i in (0, 1): call('POST', 'dashboard/purchase-orders/%d/send' % po[i])
def receive(o, part):
    ls = call('GET', 'dashboard/purchase-orders/%d' % o)['lines']
    call('POST', 'dashboard/purchase-orders/%d/receipts' % o, {'lines': [{'line_id': l['id'], 'quantity_milli': int(l['ordered_milli'] * part)} for l in ls]})
receive(po[0], 1); receive(po[1], .5)
call('POST', 'dashboard/purchase-orders/%d/cancel' % po[3], {'reason': 'QA cancelled'})
adj = lambda **k: call('POST', 'dashboard/stock-adjustments', {'branch_id': 1, **k})
adj(stock_item_id=item[1], kind='opening', quantity_milli=12000, unit_cost_minor=1800)
adj(stock_item_id=item[1], kind='waste', quantity_milli=1500, reason='spoiled', note='تلف في الثلاجة')
adj(stock_item_id=item[0], kind='count', counted_milli=43250)
inv = [call('POST', 'dashboard/supplier-invoices', b)['id'] for b in (
    {'branch_id': 1, 'supplier_id': sup[0], 'purchase_order_id': po[0], 'number': 'INV-2026/0042', 'issued_at': day(45), 'lines': [{'description': 'لحم ضأن مفروم Fresh minced lamb', 'quantity_milli': 25000, 'unit_cost_minor': 38500, 'tax_rate_bp': 1400}]},
    {'branch_id': 1, 'supplier_id': sup[0], 'number': 'INV-2026/0077', 'issued_at': day(2), 'total_minor': 1234567, 'tax_minor': 151613},
    {'branch_id': 2, 'supplier_id': sup[1], 'number': 'D-118', 'issued_at': day(1), 'total_minor': 45000})]
pay = lambda s, m, a, al, ref=None: call('POST', 'dashboard/supplier-payments', {'branch_id': 1, 'supplier_id': s, 'method': m, 'amount_minor': a, 'paid_at': day(0), 'reference': ref, 'allocations': [{'supplier_invoice_id': i, 'amount_minor': v} for i, v in al]})['id']
pays = [pay(sup[0], 'bank_transfer', 500000, [(inv[0], 500000)], 'TRX-99812/3'), pay(sup[0], 'cheque', 100000, [])]
print('suppliers', sup, 'items', item, 'orders', po, 'invoices', inv, 'payments', pays)
