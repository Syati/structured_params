import "@typespec/http";

using Http;

/** A small shop API, written the way real TypeSpec projects are. See README.md. */
@service(#{ title: "Shop" })
namespace Shop;

enum PaymentMethod {
  card,
  bank,
  konbini,
}

/** Numeric members: emitted as `type: number`, although all values are integers. */
enum Priority {
  low: 1,
  middle: 2,
  high: 3,
}

union Status {
  "draft",
  "open",
  "closed",
}

/** A named scalar: emitted as a component of its own. */
@maxLength(255)
scalar Email extends string;

@maxLength(200)
scalar Note extends string;

@minValue(1)
@maxValue(99)
scalar Quantity extends int32;

/** Spread with `...`: its properties are copied into the model. */
model Timestamps {
  @visibility(Lifecycle.Read) id: int64;
  @visibility(Lifecycle.Read) created_at: utcDateTime;
}

model Address {
  @minLength(1) @maxLength(100) city: string;
  @pattern("^[0-9]{7}$") postal_code?: string;
  country: "JP" | "US";
}

model Item {
  @minLength(1) sku: string;

  /** A `$ref` with a description: wrapped in `allOf` by OpenAPI 3.0. */
  quantity: Quantity;

  @minValueExclusive(0) price: decimal;
}

model Order {
  ...Timestamps;
  @maxLength(50) title: string;
  note?: Note | null;

  /** How to pay */
  payment: PaymentMethod;

  fallback_payment?: PaymentMethod | null;
  priority?: Priority = Priority.middle;
  status?: Status;
  email: Email;
  deliver_on?: plainDate;
  gift?: boolean = false;

  /** Where to send it */
  address: Address;

  billing?: Address | null;
  @minItems(1) @maxItems(20) items: Item[];
  @maxItems(5) tags?: string[];
  accepted_payments?: PaymentMethod[];
  kind: "order";
}

model Paging {
  @minValue(1) page?: int32 = 1;
  @minValue(1) @maxValue(100) per_page?: int32 = 20;
}

model OwnedPaging extends Paging {
  owner_id: int64;
}

/** Inherited with `extends`: emitted as its own properties plus `allOf` with the base model. */
model OrderSearch extends OwnedPaging {
  @maxLength(100) keyword: string;
  max_price?: float64;
}

@route("/orders")
interface Orders {
  @post create(@body order: Order): Order;
  @patch update(@path id: int64, @body order: MergePatchUpdate<Order>): Order;
  @post @route("/search") search(@body search: OrderSearch): Order[];
}
