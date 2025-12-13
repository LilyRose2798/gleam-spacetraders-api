import gleam/bit_array
import gleam/dict.{type Dict}
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode.{type Decoder}
import gleam/http.{type Method}
import gleam/http/request.{type Request, Request}
import gleam/http/response.{type Response}
import gleam/int
import gleam/json.{type DecodeError, type Json}
import gleam/list
import gleam/option.{type Option}
import gleam/string_tree
import gleam/uri.{type Uri}
import spacetraders_models.{
  type Account, type AccountToken, type Agent, type AgentEvent, type AgentSymbol,
  type AgentToken, type Chart, type ChartTransaction, type Contract,
  type ContractId, type Date, type Extraction, type Faction, type FactionSymbol,
  type JumpGate, type Market, type MarketTransaction, type PublicAgent,
  type ScannedShip, type ScannedSystem, type ScannedWaypoint, type Ship,
  type ShipCargo, type ShipConditionEvent, type ShipCooldown, type ShipFuel,
  type ShipModificationTransaction, type ShipModule, type ShipModuleSymbol,
  type ShipMount, type ShipMountSymbol, type ShipNav, type ShipNavFlightMode,
  type ShipRefinementProduce, type ShipRefinementYield,
  type ShipRepairTransaction, type ShipScrapTransaction, type ShipSymbol,
  type ShipType, type Shipyard, type ShipyardTransaction, type Siphon,
  type Survey, type System, type SystemSymbol, type Timestamp, type TradeSymbol,
  type Waypoint, type WaypointConstruction, type WaypointModifier,
  type WaypointSymbol, type WaypointTraitSymbol, type WaypointType,
}

fn set_body(
  req: Request(a),
  content_type: String,
  body: BitArray,
) -> Request(BitArray) {
  req
  |> request.set_header("Content-Type", content_type)
  |> request.set_body(body)
}

fn set_json_body(req: Request(a), json: Json) {
  req
  |> set_body(
    "application/json",
    json
      |> json.to_string_tree
      |> string_tree.to_string
      |> bit_array.from_string,
  )
}

pub type AuthMethod {
  AccountAuth(AccountToken)
  AgentAuth(AgentToken)
  NoAuth
}

fn make_request(
  method: Method,
  auth_method: AuthMethod,
  path: String,
) -> Request(BitArray) {
  Request(
    method: method,
    headers: case auth_method {
      NoAuth -> []
      AccountAuth(account_token) -> [
        #(
          "Authorization",
          "Bearer "
            <> spacetraders_models.account_token_to_string(account_token),
        ),
      ]
      AgentAuth(agent_token) -> [
        #(
          "Authorization",
          "Bearer " <> spacetraders_models.agent_token_to_string(agent_token),
        ),
      ]
    },
    body: <<>>,
    scheme: http.Https,
    host: "api.spacetraders.io",
    port: option.None,
    path: case path {
      "/" <> _ -> "/v2" <> path
      _ -> "/v2/" <> path
    },
    query: option.None,
  )
}

fn get(auth_method: AuthMethod, path: String) {
  make_request(http.Get, auth_method, path)
}

fn page_query_params(
  initial_query: List(#(String, String)),
  page: Option(Int),
  limit: Option(Int),
) -> List(#(String, String)) {
  let query = initial_query
  let query = case page {
    option.Some(page) -> [#("page", int.to_string(page)), ..query]
    option.None -> query
  }
  let query = case limit {
    option.Some(page) -> [#("limit", int.to_string(page)), ..query]
    option.None -> query
  }
  query
}

fn get_page(
  auth_method: AuthMethod,
  path: String,
  page: Option(Int),
  limit: Option(Int),
) {
  make_request(http.Get, auth_method, path)
  |> request.set_query(page_query_params([], page, limit))
}

fn get_page_with_query(
  auth_method: AuthMethod,
  path: String,
  page: Option(Int),
  limit: Option(Int),
  query: List(#(String, String)),
) -> Request(BitArray) {
  make_request(http.Get, auth_method, path)
  |> request.set_query(page_query_params(query, page, limit))
}

fn post(auth_method: AuthMethod, path: String) -> Request(BitArray) {
  make_request(http.Post, auth_method, path)
}

fn post_json(
  auth_method: AuthMethod,
  path: String,
  body: Json,
) -> Request(BitArray) {
  make_request(http.Post, auth_method, path) |> set_json_body(body)
}

fn patch_json(
  auth_method: AuthMethod,
  path: String,
  body: Json,
) -> Request(BitArray) {
  make_request(http.Patch, auth_method, path) |> set_json_body(body)
}

pub type ApiError {
  JsonDecodeError(DecodeError)
  RequestError(
    code: Int,
    message: String,
    data: Option(Dynamic),
    request_id: Option(String),
  )
}

fn parse_response(
  response: Response(BitArray),
  decoder: Decoder(data),
) -> Result(data, ApiError) {
  case json.parse_bits(response.body, decoder) {
    Ok(data) -> Ok(data)
    Error(err) -> Error(JsonDecodeError(err))
  }
}

fn data_decoder(decoder: Decoder(data)) -> Decoder(data) {
  use data <- decode.field("data", decoder)
  decode.success(data)
}

fn parse_data_response(
  response: Response(BitArray),
  decoder: Decoder(data),
) -> Result(data, ApiError) {
  parse_response(response, data_decoder(decoder))
}

pub type PagedData(data) {
  PagedData(data: data, meta: Meta)
}

fn paged_data_decoder(data_decoder: Decoder(data)) -> Decoder(PagedData(data)) {
  use data <- decode.field("data", data_decoder)
  use meta <- decode.field("meta", meta_decoder())
  decode.success(PagedData(data:, meta:))
}

pub type Meta {
  Meta(total: Int, page: Int, limit: Int)
}

fn meta_decoder() -> Decoder(Meta) {
  use total <- decode.field("total", decode.int)
  use page <- decode.field("page", decode.int)
  use limit <- decode.field("limit", decode.int)
  decode.success(Meta(total:, page:, limit:))
}

fn parse_paged_data_response(
  response: Response(BitArray),
  decoder: Decoder(data),
) -> Result(PagedData(data), ApiError) {
  parse_response(response, paged_data_decoder(decoder))
}

fn error_decoder() -> Decoder(ApiError) {
  use data <- decode.field("error", {
    use code <- decode.field("code", decode.int)
    use message <- decode.field("message", decode.string)
    use data <- decode.optional_field(
      "data",
      option.None,
      decode.optional(decode.dynamic),
    )
    use request_id <- decode.optional_field(
      "requestId",
      option.None,
      decode.optional(decode.string),
    )
    decode.success(RequestError(code:, message:, data:, request_id:))
  })
  decode.success(data)
}

fn parse_error_response(response: Response(BitArray)) -> Result(data, ApiError) {
  case parse_response(response, error_decoder()) {
    Ok(err) -> Error(err)
    Error(err) -> Error(err)
  }
}

pub fn get_account_request(token: AgentToken) -> Request(BitArray) {
  get(AgentAuth(token), "/my/account")
}

pub fn get_account_response(
  response: Response(BitArray),
) -> Result(Account, ApiError) {
  case response.status {
    200 ->
      parse_data_response(
        response,
        decode.field(
          "account",
          spacetraders_models.account_decoder(),
          decode.success,
        ),
      )
    _ -> parse_error_response(response)
  }
}

pub type AgentRegistered {
  AgentRegistered(
    token: AgentToken,
    agent: Agent,
    faction: Faction,
    contract: Contract,
    ships: List(Ship),
  )
}

pub fn register_new_agent_request(
  token: AccountToken,
  agent_symbol: AgentSymbol,
  faction_symbol: FactionSymbol,
) -> Request(BitArray) {
  post_json(
    AccountAuth(token),
    "/register",
    json.object([
      #("symbol", spacetraders_models.agent_symbol_to_json(agent_symbol)),
      #("faction", spacetraders_models.faction_symbol_to_json(faction_symbol)),
    ]),
  )
}

pub fn register_new_agent_response(
  response: Response(BitArray),
) -> Result(AgentRegistered, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use token <- decode.field(
          "token",
          spacetraders_models.agent_token_decoder(),
        )
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        use faction <- decode.field(
          "faction",
          spacetraders_models.faction_decoder(),
        )
        use contract <- decode.field(
          "contract",
          spacetraders_models.contract_decoder(),
        )
        use ships <- decode.field(
          "ships",
          decode.list(spacetraders_models.ship_decoder()),
        )
        decode.success(AgentRegistered(
          token:,
          agent:,
          faction:,
          contract:,
          ships:,
        ))
      })
    _ -> parse_error_response(response)
  }
}

pub fn list_public_agents_request(
  page: Option(Int),
  limit: Option(Int),
) -> Request(BitArray) {
  get_page(NoAuth, "/agents", page, limit)
}

pub fn list_public_agents_response(
  response: Response(BitArray),
) -> Result(PagedData(List(PublicAgent)), ApiError) {
  case response.status {
    200 ->
      parse_paged_data_response(
        response,
        decode.list(spacetraders_models.public_agent_decoder()),
      )
    _ -> parse_error_response(response)
  }
}

pub fn get_public_agent_request(agent_symbol: AgentSymbol) -> Request(BitArray) {
  get(
    NoAuth,
    "/agents/" <> spacetraders_models.agent_symbol_to_string(agent_symbol),
  )
}

pub fn get_public_agent_response(
  response: Response(BitArray),
) -> Result(PublicAgent, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, spacetraders_models.public_agent_decoder())
    _ -> parse_error_response(response)
  }
}

pub fn get_agent_request(token: AgentToken) -> Request(BitArray) {
  get(AgentAuth(token), "/my/agent")
}

pub fn get_agent_response(
  response: Response(BitArray),
) -> Result(Agent, ApiError) {
  case response.status {
    200 -> parse_data_response(response, spacetraders_models.agent_decoder())
    _ -> parse_error_response(response)
  }
}

pub fn get_agent_events_request(token: AgentToken) -> Request(BitArray) {
  get(AgentAuth(token), "/my/agent/events")
}

pub fn get_agent_events_response(
  response: Response(BitArray),
) -> Result(List(AgentEvent), ApiError) {
  case response.status {
    200 ->
      parse_data_response(
        response,
        decode.list(spacetraders_models.agent_event_decoder()),
      )
    _ -> parse_error_response(response)
  }
}

pub fn list_contracts_request(
  token: AgentToken,
  page: Option(Int),
  limit: Option(Int),
) -> Request(BitArray) {
  get_page(AgentAuth(token), "/my/contracts", page, limit)
}

pub fn list_contracts_response(
  response: Response(BitArray),
) -> Result(PagedData(List(Contract)), ApiError) {
  case response.status {
    200 ->
      parse_paged_data_response(
        response,
        decode.list(spacetraders_models.contract_decoder()),
      )
    _ -> parse_error_response(response)
  }
}

pub fn get_contract_request(
  token: AgentToken,
  contract_id: ContractId,
) -> Request(BitArray) {
  get(
    AgentAuth(token),
    "/my/contracts/" <> spacetraders_models.contract_id_to_string(contract_id),
  )
}

pub fn get_contract_response(
  response: Response(BitArray),
) -> Result(Contract, ApiError) {
  case response.status {
    200 -> parse_data_response(response, spacetraders_models.contract_decoder())
    _ -> parse_error_response(response)
  }
}

pub type ContractAccepted {
  ContractAccepted(contract: Contract, agent: Agent)
}

pub fn accept_contract_request(
  token: AgentToken,
  contract_id: ContractId,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/contracts/"
      <> spacetraders_models.contract_id_to_string(contract_id)
      <> "/accept",
  )
}

pub fn accept_contract_response(
  response: Response(BitArray),
) -> Result(ContractAccepted, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, {
        use contract <- decode.field(
          "contract",
          spacetraders_models.contract_decoder(),
        )
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        decode.success(ContractAccepted(contract:, agent:))
      })
    _ -> parse_error_response(response)
  }
}

pub type ContractFulfilled {
  ContractFulfilled(contract: Contract, agent: Agent)
}

pub fn fulfill_contract_request(
  token: AgentToken,
  contract_id: ContractId,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/contracts/"
      <> spacetraders_models.contract_id_to_string(contract_id)
      <> "/fulfill",
  )
}

pub fn fulfill_contract_response(
  response: Response(BitArray),
) -> Result(ContractFulfilled, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, {
        use contract <- decode.field(
          "contract",
          spacetraders_models.contract_decoder(),
        )
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        decode.success(ContractFulfilled(contract:, agent:))
      })
    _ -> parse_error_response(response)
  }
}

pub type ContractCargoDelivered {
  ContractCargoDelivered(contract: Contract, cargo: ShipCargo)
}

pub fn deliver_contract_cargo_request(
  token: AgentToken,
  contract_id: ContractId,
  ship_symbol: ShipSymbol,
  trade_symbol: TradeSymbol,
  units: Int,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/contracts/"
      <> spacetraders_models.contract_id_to_string(contract_id)
      <> "/deliver",
    json.object([
      #("shipSymbol", spacetraders_models.ship_symbol_to_json(ship_symbol)),
      #("tradeSymbol", spacetraders_models.trade_symbol_to_json(trade_symbol)),
      #("units", json.int(units)),
    ]),
  )
}

pub fn deliver_contract_cargo_response(
  response: Response(BitArray),
) -> Result(ContractCargoDelivered, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, {
        use contract <- decode.field(
          "contract",
          spacetraders_models.contract_decoder(),
        )
        use cargo <- decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        decode.success(ContractCargoDelivered(contract:, cargo:))
      })
    _ -> parse_error_response(response)
  }
}

pub type ExportToImportMap =
  Dict(TradeSymbol, List(TradeSymbol))

pub fn get_supply_chain_request() -> Request(BitArray) {
  get(NoAuth, "/market/supply-chain")
}

pub fn get_supply_chain_response(
  response: Response(BitArray),
) -> Result(ExportToImportMap, ApiError) {
  case response.status {
    200 ->
      parse_data_response(
        response,
        decode.field(
          "exportToImportMap",
          decode.dict(
            spacetraders_models.trade_symbol_decoder(),
            decode.list(spacetraders_models.trade_symbol_decoder()),
          ),
          decode.success,
        ),
      )
    _ -> parse_error_response(response)
  }
}

pub fn list_factions_request(
  page: Option(Int),
  limit: Option(Int),
) -> Request(BitArray) {
  get_page(NoAuth, "/factions", page, limit)
}

pub fn list_factions_response(
  response: Response(BitArray),
) -> Result(PagedData(List(Faction)), ApiError) {
  case response.status {
    200 ->
      parse_paged_data_response(
        response,
        decode.list(spacetraders_models.faction_decoder()),
      )
    _ -> parse_error_response(response)
  }
}

pub fn get_faction_request(symbol: FactionSymbol) -> Request(BitArray) {
  get(
    NoAuth,
    "/factions/" <> spacetraders_models.faction_symbol_to_string(symbol),
  )
}

pub fn get_faction_response(
  response: Response(BitArray),
) -> Result(Faction, ApiError) {
  case response.status {
    200 -> parse_data_response(response, spacetraders_models.faction_decoder())
    _ -> parse_error_response(response)
  }
}

pub type FactionReputation {
  FactionReputation(symbol: FactionSymbol, reputation: Int)
}

pub fn get_my_factions_request(
  token: AgentToken,
  page: Option(Int),
  limit: Option(Int),
) -> Request(BitArray) {
  get_page(AgentAuth(token), "/my/factions", page, limit)
}

pub fn get_my_factions_response(
  response: Response(BitArray),
) -> Result(PagedData(List(FactionReputation)), ApiError) {
  case response.status {
    200 ->
      parse_paged_data_response(
        response,
        decode.list({
          use symbol <- decode.field(
            "symbol",
            spacetraders_models.faction_symbol_decoder(),
          )
          use reputation <- decode.field("reputation", decode.int)
          decode.success(FactionReputation(symbol:, reputation:))
        }),
      )
    _ -> parse_error_response(response)
  }
}

pub fn list_ships_request(
  token: AgentToken,
  page: Option(Int),
  limit: Option(Int),
) -> Request(BitArray) {
  get_page(AgentAuth(token), "/my/ships", page, limit)
}

pub fn list_ships_response(
  response: Response(BitArray),
) -> Result(PagedData(List(Ship)), ApiError) {
  case response.status {
    200 ->
      parse_paged_data_response(
        response,
        decode.list(spacetraders_models.ship_decoder()),
      )
    _ -> parse_error_response(response)
  }
}

pub type ShipPurchased {
  ShipPurchased(ship: Ship, agent: Agent, transaction: ShipyardTransaction)
}

pub fn purchase_ship_request(
  token: AgentToken,
  ship_type: ShipType,
  waypoint_symbol: WaypointSymbol,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships",
    json.object([
      #("shipType", spacetraders_models.ship_type_to_json(ship_type)),
      #(
        "waypointSymbol",
        spacetraders_models.waypoint_symbol_to_json(waypoint_symbol),
      ),
    ]),
  )
}

pub fn purchase_ship_response(
  response: Response(BitArray),
) -> Result(ShipPurchased, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use ship <- decode.field("ship", spacetraders_models.ship_decoder())
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        use transaction <- decode.field(
          "transaction",
          spacetraders_models.shipyard_transaction_decoder(),
        )
        decode.success(ShipPurchased(ship:, agent:, transaction:))
      })
    _ -> parse_error_response(response)
  }
}

pub fn get_ship_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  get(
    AgentAuth(token),
    "/my/ships/" <> spacetraders_models.ship_symbol_to_string(ship_symbol),
  )
}

pub fn get_ship_response(response: Response(BitArray)) -> Result(Ship, ApiError) {
  case response.status {
    200 -> parse_data_response(response, spacetraders_models.ship_decoder())
    _ -> parse_error_response(response)
  }
}

pub type ChartCreated {
  ChartCreated(
    chart: Chart,
    waypoint: Waypoint,
    transaction: ChartTransaction,
    agent: Agent,
  )
}

pub fn create_chart_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/chart",
  )
}

pub fn create_chart_response(
  response: Response(BitArray),
) -> Result(ChartCreated, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use chart <- decode.field("chart", spacetraders_models.chart_decoder())
        use waypoint <- decode.field(
          "waypoint",
          spacetraders_models.waypoint_decoder(),
        )
        use transaction <- decode.field(
          "transaction",
          spacetraders_models.chart_transaction_decoder(),
        )
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        decode.success(ChartCreated(chart:, waypoint:, transaction:, agent:))
      })
    _ -> parse_error_response(response)
  }
}

pub fn negotiate_contract_request(
  token: AgentToken,
  ship_symbol: String,
) -> Request(BitArray) {
  post(AgentAuth(token), "/my/ships/" <> ship_symbol <> "/negotiate/contract")
}

pub fn negotiate_contract_response(
  response: Response(BitArray),
) -> Result(Contract, ApiError) {
  case response.status {
    201 ->
      parse_data_response(
        response,
        decode.field(
          "contract",
          spacetraders_models.contract_decoder(),
          decode.success,
        ),
      )
    _ -> parse_error_response(response)
  }
}

pub fn get_ship_cooldown_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  get(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/cooldown",
  )
}

pub fn get_ship_cooldown_response(
  response: Response(BitArray),
) -> Result(Option(ShipCooldown), ApiError) {
  case response.status {
    200 ->
      parse_data_response(
        response,
        decode.field(
          "cooldown",
          spacetraders_models.ship_cooldown_decoder(),
          fn(cooldown) { decode.success(option.Some(cooldown)) },
        ),
      )
    204 -> Ok(option.None)
    _ -> parse_error_response(response)
  }
}

pub fn dock_ship_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/dock",
  )
}

pub fn dock_ship_response(
  response: Response(BitArray),
) -> Result(ShipNav, ApiError) {
  case response.status {
    200 ->
      parse_data_response(
        response,
        decode.field(
          "nav",
          spacetraders_models.ship_nav_decoder(),
          decode.success,
        ),
      )
    _ -> parse_error_response(response)
  }
}

pub type ResourcesExtracted {
  ResourcesExtracted(
    extraction: Extraction,
    cooldown: ShipCooldown,
    cargo: ShipCargo,
    modifiers: List(WaypointModifier),
    events: List(ShipConditionEvent),
  )
}

fn resources_extracted_decoder() -> Decoder(ResourcesExtracted) {
  use extraction <- decode.field(
    "extraction",
    spacetraders_models.extraction_decoder(),
  )
  use cooldown <- decode.field(
    "cooldown",
    spacetraders_models.ship_cooldown_decoder(),
  )
  use cargo <- decode.field("cargo", spacetraders_models.ship_cargo_decoder())
  use modifiers <- decode.field(
    "modifiers",
    decode.list(spacetraders_models.waypoint_modifier_decoder()),
  )
  use events <- decode.field(
    "events",
    decode.list(spacetraders_models.ship_condition_event_decoder()),
  )
  decode.success(ResourcesExtracted(
    extraction:,
    cooldown:,
    cargo:,
    modifiers:,
    events:,
  ))
}

pub fn extract_resources_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/extract",
  )
}

pub fn extract_resources_response(
  response: Response(BitArray),
) -> Result(ResourcesExtracted, ApiError) {
  case response.status {
    201 -> parse_data_response(response, resources_extracted_decoder())
    _ -> parse_error_response(response)
  }
}

pub fn extract_resources_with_survey_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  survey: Survey,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/extract/survey",
    spacetraders_models.survey_to_json(survey),
  )
}

pub fn extract_resources_with_survey_response(
  response: Response(BitArray),
) -> Result(ResourcesExtracted, ApiError) {
  case response.status {
    201 -> parse_data_response(response, resources_extracted_decoder())
    _ -> parse_error_response(response)
  }
}

pub fn jettison_cargo_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  trade_symbol: TradeSymbol,
  units: Int,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/jettison",
    json.object([
      #("symbol", spacetraders_models.trade_symbol_to_json(trade_symbol)),
      #("units", json.int(units)),
    ]),
  )
}

pub fn jettison_cargo_response(
  response: Response(BitArray),
) -> Result(ShipCargo, ApiError) {
  case response.status {
    200 ->
      parse_data_response(
        response,
        decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
          decode.success,
        ),
      )
    _ -> parse_error_response(response)
  }
}

pub type ShipJumped {
  ShipJumped(
    nav: ShipNav,
    cooldown: ShipCooldown,
    transaction: MarketTransaction,
    agent: Agent,
  )
}

pub fn jump_ship_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  waypoint_symbol: WaypointSymbol,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/jump",
    json.object([
      #(
        "waypointSymbol",
        spacetraders_models.waypoint_symbol_to_json(waypoint_symbol),
      ),
    ]),
  )
}

pub fn jump_ship_response(
  response: Response(BitArray),
) -> Result(ShipJumped, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, {
        use nav <- decode.field("nav", spacetraders_models.ship_nav_decoder())
        use cooldown <- decode.field(
          "cooldown",
          spacetraders_models.ship_cooldown_decoder(),
        )
        use transaction <- decode.field(
          "transaction",
          spacetraders_models.market_transaction_decoder(),
        )
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        decode.success(ShipJumped(nav:, cooldown:, transaction:, agent:))
      })
    _ -> parse_error_response(response)
  }
}

pub type SystemsScan {
  SystemsScan(cooldown: ShipCooldown, systems: List(ScannedSystem))
}

pub fn scan_systems_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/scan/systems",
  )
}

pub fn scan_systems_response(
  response: Response(BitArray),
) -> Result(SystemsScan, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use cooldown <- decode.field(
          "cooldown",
          spacetraders_models.ship_cooldown_decoder(),
        )
        use systems <- decode.field(
          "systems",
          decode.list(spacetraders_models.scanned_system_decoder()),
        )
        decode.success(SystemsScan(cooldown:, systems:))
      })
    _ -> parse_error_response(response)
  }
}

pub fn scan_waypoints_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/scan/waypoints",
  )
}

pub type WaypointsScan {
  WaypointsScan(cooldown: ShipCooldown, waypoints: List(ScannedWaypoint))
}

pub fn scan_waypoints_response(
  response: Response(BitArray),
) -> Result(WaypointsScan, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use cooldown <- decode.field(
          "cooldown",
          spacetraders_models.ship_cooldown_decoder(),
        )
        use waypoints <- decode.field(
          "waypoints",
          decode.list(spacetraders_models.scanned_waypoint_decoder()),
        )
        decode.success(WaypointsScan(cooldown:, waypoints:))
      })
    _ -> parse_error_response(response)
  }
}

pub type ShipsScan {
  ShipsScan(cooldown: ShipCooldown, ships: List(ScannedShip))
}

pub fn scan_ships_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/scan/ships",
  )
}

pub fn scan_ships_response(
  response: Response(BitArray),
) -> Result(ShipsScan, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use cooldown <- decode.field(
          "cooldown",
          spacetraders_models.ship_cooldown_decoder(),
        )
        use ships <- decode.field(
          "ships",
          decode.list(spacetraders_models.scanned_ship_decoder()),
        )
        decode.success(ShipsScan(cooldown:, ships:))
      })
    _ -> parse_error_response(response)
  }
}

pub type ShipScrapped {
  ShipScrapped(agent: Agent, transaction: ShipScrapTransaction)
}

pub fn scrap_ship_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/scrap",
  )
}

pub fn scrap_ship_response(
  response: Response(BitArray),
) -> Result(ShipScrapped, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, {
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        use transaction <- decode.field(
          "transaction",
          spacetraders_models.ship_scrap_transaction_decoder(),
        )
        decode.success(ShipScrapped(agent:, transaction:))
      })
    _ -> parse_error_response(response)
  }
}

pub fn get_scrap_ship_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  get(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/scrap",
  )
}

pub fn get_scrap_ship_response(
  response: Response(BitArray),
) -> Result(ShipScrapTransaction, ApiError) {
  case response.status {
    200 ->
      parse_data_response(
        response,
        decode.field(
          "transaction",
          spacetraders_models.ship_scrap_transaction_decoder(),
          decode.success,
        ),
      )
    _ -> parse_error_response(response)
  }
}

pub type ShipNavigated {
  ShipNavigated(nav: ShipNav, fuel: ShipFuel, events: List(ShipConditionEvent))
}

pub fn navigate_ship_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  waypoint_symbol: WaypointSymbol,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/navigate",
    json.object([
      #(
        "waypointSymbol",
        spacetraders_models.waypoint_symbol_to_json(waypoint_symbol),
      ),
    ]),
  )
}

pub fn navigate_ship_response(
  response: Response(BitArray),
) -> Result(ShipNavigated, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, {
        use nav <- decode.field("nav", spacetraders_models.ship_nav_decoder())
        use fuel <- decode.field(
          "fuel",
          spacetraders_models.ship_fuel_decoder(),
        )
        use events <- decode.field(
          "events",
          decode.list(spacetraders_models.ship_condition_event_decoder()),
        )
        decode.success(ShipNavigated(nav:, fuel:, events:))
      })
    _ -> parse_error_response(response)
  }
}

pub type ShipWarped {
  ShipWarped(nav: ShipNav, fuel: ShipFuel, events: List(ShipConditionEvent))
}

pub fn warp_ship_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  waypoint_symbol: WaypointSymbol,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/warp",
    json.object([
      #(
        "waypointSymbol",
        spacetraders_models.waypoint_symbol_to_json(waypoint_symbol),
      ),
    ]),
  )
}

pub fn warp_ship_response(
  response: Response(BitArray),
) -> Result(ShipWarped, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, {
        use nav <- decode.field("nav", spacetraders_models.ship_nav_decoder())
        use fuel <- decode.field(
          "fuel",
          spacetraders_models.ship_fuel_decoder(),
        )
        use events <- decode.field(
          "events",
          decode.list(spacetraders_models.ship_condition_event_decoder()),
        )
        decode.success(ShipWarped(nav:, fuel:, events:))
      })
    _ -> parse_error_response(response)
  }
}

pub fn orbit_ship_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/orbit",
  )
}

pub fn orbit_ship_response(
  response: Response(BitArray),
) -> Result(ShipNav, ApiError) {
  case response.status {
    200 ->
      parse_data_response(
        response,
        decode.field(
          "nav",
          spacetraders_models.ship_nav_decoder(),
          decode.success,
        ),
      )
    _ -> parse_error_response(response)
  }
}

pub type CargoPurchased {
  CargoPurchased(cargo: ShipCargo, transaction: MarketTransaction, agent: Agent)
}

pub fn purchase_cargo_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  trade_symbol: TradeSymbol,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/purchase",
    json.object([
      #("symbol", spacetraders_models.trade_symbol_to_json(trade_symbol)),
    ]),
  )
}

pub fn purchase_cargo_response(
  response: Response(BitArray),
) -> Result(CargoPurchased, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use cargo <- decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        use transaction <- decode.field(
          "transaction",
          spacetraders_models.market_transaction_decoder(),
        )
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        decode.success(CargoPurchased(cargo:, transaction:, agent:))
      })
    _ -> parse_error_response(response)
  }
}

pub type ShipRefined {
  ShipRefined(
    cargo: ShipCargo,
    cooldown: ShipCooldown,
    produced: List(ShipRefinementYield),
    consumed: List(ShipRefinementYield),
  )
}

pub fn refine_ship_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  produce: ShipRefinementProduce,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/refine",
    json.object([
      #("produce", spacetraders_models.ship_refinement_produce_to_json(produce)),
    ]),
  )
}

pub fn refine_ship_response(
  response: Response(BitArray),
) -> Result(ShipRefined, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use cargo <- decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        use cooldown <- decode.field(
          "cooldown",
          spacetraders_models.ship_cooldown_decoder(),
        )
        use produced <- decode.field(
          "produced",
          decode.list(spacetraders_models.ship_refinement_yield_decoder()),
        )
        use consumed <- decode.field(
          "consumed",
          decode.list(spacetraders_models.ship_refinement_yield_decoder()),
        )
        decode.success(ShipRefined(cargo:, cooldown:, produced:, consumed:))
      })
    _ -> parse_error_response(response)
  }
}

pub type ShipRefueled {
  ShipRefueled(
    agent: Agent,
    fuel: ShipFuel,
    cargo: ShipCargo,
    transaction: MarketTransaction,
  )
}

pub fn refuel_ship_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  units: Option(Int),
  from_cargo: Option(Bool),
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/refuel",
    json.object([
      #("units", json.nullable(units, json.int)),
      #("fromCargo", json.nullable(from_cargo, json.bool)),
    ]),
  )
}

pub fn refuel_ship_response(
  response: Response(BitArray),
) -> Result(ShipRefueled, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, {
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        use fuel <- decode.field(
          "fuel",
          spacetraders_models.ship_fuel_decoder(),
        )
        use cargo <- decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        use transaction <- decode.field(
          "transaction",
          spacetraders_models.market_transaction_decoder(),
        )
        decode.success(ShipRefueled(agent:, fuel:, cargo:, transaction:))
      })
    _ -> parse_error_response(response)
  }
}

pub type ShipRepaired {
  ShipRepaired(agent: Agent, ship: Ship, transaction: ShipRepairTransaction)
}

pub fn repair_ship_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/repair",
  )
}

pub fn repair_ship_response(
  response: Response(BitArray),
) -> Result(ShipRepaired, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, {
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        use ship <- decode.field("ship", spacetraders_models.ship_decoder())
        use transaction <- decode.field(
          "transaction",
          spacetraders_models.ship_repair_transaction_decoder(),
        )
        decode.success(ShipRepaired(agent:, ship:, transaction:))
      })
    _ -> parse_error_response(response)
  }
}

pub fn get_repair_ship_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  get(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/repair",
  )
}

pub fn get_repair_ship_response(
  response: Response(BitArray),
) -> Result(ShipRepairTransaction, ApiError) {
  case response.status {
    200 ->
      parse_data_response(
        response,
        decode.field(
          "transaction",
          spacetraders_models.ship_repair_transaction_decoder(),
          decode.success,
        ),
      )
    _ -> parse_error_response(response)
  }
}

pub type CargoSold {
  CargoSold(cargo: ShipCargo, transaction: MarketTransaction, agent: Agent)
}

pub fn sell_cargo_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  trade_symbol: TradeSymbol,
  units: Int,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/sell",
    json.object([
      #("symbol", spacetraders_models.trade_symbol_to_json(trade_symbol)),
      #("units", json.int(units)),
    ]),
  )
}

pub fn sell_cargo_response(
  response: Response(BitArray),
) -> Result(CargoSold, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use cargo <- decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        use transaction <- decode.field(
          "transaction",
          spacetraders_models.market_transaction_decoder(),
        )
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        decode.success(CargoSold(cargo:, transaction:, agent:))
      })
    _ -> parse_error_response(response)
  }
}

pub type ResourcesSiphoned {
  ResourcesSiphoned(
    siphon: Siphon,
    cooldown: ShipCooldown,
    cargo: ShipCargo,
    events: List(ShipConditionEvent),
  )
}

pub fn siphon_resources_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/siphon",
  )
}

pub fn siphon_resources_response(
  response: Response(BitArray),
) -> Result(ResourcesSiphoned, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use siphon <- decode.field(
          "siphon",
          spacetraders_models.siphon_decoder(),
        )
        use cooldown <- decode.field(
          "cooldown",
          spacetraders_models.ship_cooldown_decoder(),
        )
        use cargo <- decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        use events <- decode.field(
          "events",
          decode.list(spacetraders_models.ship_condition_event_decoder()),
        )
        decode.success(ResourcesSiphoned(siphon:, cooldown:, cargo:, events:))
      })
    _ -> parse_error_response(response)
  }
}

pub type SurveyCreated {
  SurveyCreated(cooldown: ShipCooldown, surveys: List(Survey))
}

pub fn create_survey_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  post(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/survey",
  )
}

pub fn create_survey_response(
  response: Response(BitArray),
) -> Result(SurveyCreated, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use cooldown <- decode.field(
          "cooldown",
          spacetraders_models.ship_cooldown_decoder(),
        )
        use surveys <- decode.field(
          "surveys",
          decode.list(spacetraders_models.survey_decoder()),
        )
        decode.success(SurveyCreated(cooldown:, surveys:))
      })
    _ -> parse_error_response(response)
  }
}

pub type CargoTransferred {
  CargoTransferred(cargo: ShipCargo, target_cargo: ShipCargo)
}

pub fn transfer_cargo_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  trade_symbol: TradeSymbol,
  units: Int,
  target_ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/transfer",
    json.object([
      #("tradeSymbol", spacetraders_models.trade_symbol_to_json(trade_symbol)),
      #("units", json.int(units)),
      #(
        "shipSymbol",
        spacetraders_models.ship_symbol_to_json(target_ship_symbol),
      ),
    ]),
  )
}

pub fn transfer_cargo_response(
  response: Response(BitArray),
) -> Result(CargoTransferred, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, {
        use cargo <- decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        use target_cargo <- decode.field(
          "targetCargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        decode.success(CargoTransferred(cargo:, target_cargo:))
      })
    _ -> parse_error_response(response)
  }
}

pub fn get_ship_cargo_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  get(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/cargo",
  )
}

pub fn get_ship_cargo_response(
  response: Response(BitArray),
) -> Result(ShipCargo, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, spacetraders_models.ship_cargo_decoder())
    _ -> parse_error_response(response)
  }
}

pub fn get_ship_modules_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  get(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/modules",
  )
}

pub fn get_ship_modules_response(
  response: Response(BitArray),
) -> Result(List(ShipModule), ApiError) {
  case response.status {
    200 ->
      parse_data_response(
        response,
        decode.list(spacetraders_models.ship_module_decoder()),
      )
    _ -> parse_error_response(response)
  }
}

pub type ShipModuleInstalled {
  ShipModuleInstalled(
    agent: Agent,
    modules: List(ShipModule),
    cargo: ShipCargo,
    transaction: ShipModificationTransaction,
  )
}

pub fn install_ship_module_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  ship_module_symbol: ShipModuleSymbol,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/modules/install",
    json.object([
      #(
        "symbol",
        spacetraders_models.ship_module_symbol_to_json(ship_module_symbol),
      ),
    ]),
  )
}

pub fn install_ship_module_response(
  response: Response(BitArray),
) -> Result(ShipModuleInstalled, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        use modules <- decode.field(
          "modules",
          decode.list(spacetraders_models.ship_module_decoder()),
        )
        use cargo <- decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        use transaction <- decode.field(
          "transaction",
          spacetraders_models.ship_modification_transaction_decoder(),
        )
        decode.success(ShipModuleInstalled(
          agent:,
          modules:,
          cargo:,
          transaction:,
        ))
      })
    _ -> parse_error_response(response)
  }
}

pub type ShipModuleRemoved {
  ShipModuleRemoved(
    agent: Agent,
    modules: List(ShipModule),
    cargo: ShipCargo,
    transaction: ShipModificationTransaction,
  )
}

pub fn remove_ship_module_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  ship_module_symbol: ShipModuleSymbol,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/modules/remove",
    json.object([
      #(
        "symbol",
        spacetraders_models.ship_module_symbol_to_json(ship_module_symbol),
      ),
    ]),
  )
}

pub fn remove_ship_module_response(
  response: Response(BitArray),
) -> Result(ShipModuleRemoved, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        use modules <- decode.field(
          "modules",
          decode.list(spacetraders_models.ship_module_decoder()),
        )
        use cargo <- decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        use transaction <- decode.field(
          "transaction",
          spacetraders_models.ship_modification_transaction_decoder(),
        )
        decode.success(ShipModuleRemoved(agent:, modules:, cargo:, transaction:))
      })
    _ -> parse_error_response(response)
  }
}

pub fn get_ship_mounts_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  get(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/mounts",
  )
}

pub fn get_ship_mounts_response(
  response: Response(BitArray),
) -> Result(List(ShipMount), ApiError) {
  case response.status {
    200 ->
      parse_data_response(
        response,
        decode.list(spacetraders_models.ship_mount_decoder()),
      )
    _ -> parse_error_response(response)
  }
}

pub type ShipMountInstalled {
  ShipMountInstalled(
    agent: Agent,
    mounts: List(ShipMount),
    cargo: ShipCargo,
    transaction: ShipModificationTransaction,
  )
}

pub fn install_ship_mount_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  ship_mount_symbol: ShipMountSymbol,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/mounts/install",
    json.object([
      #(
        "symbol",
        spacetraders_models.ship_mount_symbol_to_json(ship_mount_symbol),
      ),
    ]),
  )
}

pub fn install_ship_mount_response(
  response: Response(BitArray),
) -> Result(ShipMountInstalled, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        use mounts <- decode.field(
          "mounts",
          decode.list(spacetraders_models.ship_mount_decoder()),
        )
        use cargo <- decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        use transaction <- decode.field(
          "transaction",
          spacetraders_models.ship_modification_transaction_decoder(),
        )
        decode.success(ShipMountInstalled(agent:, mounts:, cargo:, transaction:))
      })
    _ -> parse_error_response(response)
  }
}

pub type ShipMountRemoved {
  ShipMountRemoved(
    agent: Agent,
    mounts: List(ShipMount),
    cargo: ShipCargo,
    transaction: ShipModificationTransaction,
  )
}

pub fn remove_ship_mount_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  ship_mount_symbol: ShipMountSymbol,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/mounts/remove",
    json.object([
      #(
        "symbol",
        spacetraders_models.ship_mount_symbol_to_json(ship_mount_symbol),
      ),
    ]),
  )
}

pub fn remove_ship_mount_response(
  response: Response(BitArray),
) -> Result(ShipMountRemoved, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use agent <- decode.field("agent", spacetraders_models.agent_decoder())
        use mounts <- decode.field(
          "mounts",
          decode.list(spacetraders_models.ship_mount_decoder()),
        )
        use cargo <- decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        use transaction <- decode.field(
          "transaction",
          spacetraders_models.ship_modification_transaction_decoder(),
        )
        decode.success(ShipMountRemoved(agent:, mounts:, cargo:, transaction:))
      })
    _ -> parse_error_response(response)
  }
}

pub fn get_ship_nav_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
) -> Request(BitArray) {
  get(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/nav",
  )
}

pub fn get_ship_nav_response(
  response: Response(BitArray),
) -> Result(ShipNav, ApiError) {
  case response.status {
    200 -> parse_data_response(response, spacetraders_models.ship_nav_decoder())
    _ -> parse_error_response(response)
  }
}

pub type ShipNavPatched {
  ShipNavPatched(nav: ShipNav, fuel: ShipFuel, events: List(ShipConditionEvent))
}

pub fn patch_ship_nav_request(
  token: AgentToken,
  ship_symbol: ShipSymbol,
  flight_mode: ShipNavFlightMode,
) -> Request(BitArray) {
  patch_json(
    AgentAuth(token),
    "/my/ships/"
      <> spacetraders_models.ship_symbol_to_string(ship_symbol)
      <> "/nav",
    json.object([
      #(
        "flightMode",
        spacetraders_models.ship_nav_flight_mode_to_json(flight_mode),
      ),
    ]),
  )
}

pub fn patch_ship_nav_response(
  response: Response(BitArray),
) -> Result(ShipNavPatched, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, {
        use nav <- decode.field("nav", spacetraders_models.ship_nav_decoder())
        use fuel <- decode.field(
          "fuel",
          spacetraders_models.ship_fuel_decoder(),
        )
        use events <- decode.field(
          "events",
          decode.list(spacetraders_models.ship_condition_event_decoder()),
        )
        decode.success(ShipNavPatched(nav:, fuel:, events:))
      })
    _ -> parse_error_response(response)
  }
}

pub type ServerStatus {
  ServerStatus(
    status: String,
    version: String,
    reset_date: Date,
    description: String,
    stats: ServerStats,
    health: ServerHealth,
    leaderboards: ServerLeaderboards,
    server_resets: ServerResets,
    announcements: List(ServerAnnouncement),
    links: List(ServerLink),
  )
}

fn server_status_decoder() -> Decoder(ServerStatus) {
  use status <- decode.field("status", decode.string)
  use version <- decode.field("version", decode.string)
  use reset_date <- decode.field(
    "resetDate",
    spacetraders_models.date_decoder(),
  )
  use description <- decode.field("description", decode.string)
  use stats <- decode.field("stats", server_stats_decoder())
  use health <- decode.field("health", server_health_decoder())
  use leaderboards <- decode.field(
    "leaderboards",
    server_leaderboards_decoder(),
  )
  use server_resets <- decode.field("serverResets", server_resets_decoder())
  use announcements <- decode.field(
    "announcements",
    decode.list(announcement_decoder()),
  )
  use links <- decode.field("links", decode.list(server_link_decoder()))
  decode.success(ServerStatus(
    status:,
    version:,
    reset_date:,
    description:,
    stats:,
    health:,
    leaderboards:,
    server_resets:,
    announcements:,
    links:,
  ))
}

pub type ServerStats {
  ServerStats(
    accounts: Option(Int),
    agents: Int,
    ships: Int,
    systems: Int,
    waypoints: Int,
  )
}

fn server_stats_decoder() -> Decoder(ServerStats) {
  use accounts <- decode.optional_field(
    "accounts",
    option.None,
    decode.optional(decode.int),
  )
  use agents <- decode.field("agents", decode.int)
  use ships <- decode.field("ships", decode.int)
  use systems <- decode.field("systems", decode.int)
  use waypoints <- decode.field("waypoints", decode.int)
  decode.success(ServerStats(accounts:, agents:, ships:, systems:, waypoints:))
}

pub type ServerHealth {
  ServerHealth(last_market_update: Option(Timestamp))
}

fn server_health_decoder() -> Decoder(ServerHealth) {
  use last_market_update <- decode.optional_field(
    "lastMarketUpdate",
    option.None,
    decode.optional(spacetraders_models.timestamp_decoder()),
  )
  decode.success(ServerHealth(last_market_update:))
}

pub type ServerCreditLeaderboardEntry {
  ServerCreditLeaderboardEntry(agent_symbol: AgentSymbol, credits: Int)
}

fn server_credit_leaderboard_entry_decoder() -> Decoder(
  ServerCreditLeaderboardEntry,
) {
  use agent_symbol <- decode.field(
    "agentSymbol",
    spacetraders_models.agent_symbol_decoder(),
  )
  use credits <- decode.field("credits", decode.int)
  decode.success(ServerCreditLeaderboardEntry(agent_symbol:, credits:))
}

pub type ServerChartLeaderboardEntry {
  ServerChartLeaderboardEntry(agent_symbol: AgentSymbol, chart_count: Int)
}

fn server_chart_leaderboard_entry_decoder() -> Decoder(
  ServerChartLeaderboardEntry,
) {
  use agent_symbol <- decode.field(
    "agentSymbol",
    spacetraders_models.agent_symbol_decoder(),
  )
  use chart_count <- decode.field("chartCount", decode.int)
  decode.success(ServerChartLeaderboardEntry(agent_symbol:, chart_count:))
}

pub type ServerLeaderboards {
  ServerLeaderboards(
    most_credits: List(ServerCreditLeaderboardEntry),
    most_submitted_charts: List(ServerChartLeaderboardEntry),
  )
}

fn server_leaderboards_decoder() -> Decoder(ServerLeaderboards) {
  use most_credits <- decode.field(
    "mostCredits",
    decode.list(server_credit_leaderboard_entry_decoder()),
  )
  use most_submitted_charts <- decode.field(
    "mostSubmittedCharts",
    decode.list(server_chart_leaderboard_entry_decoder()),
  )
  decode.success(ServerLeaderboards(most_credits:, most_submitted_charts:))
}

pub type ServerResets {
  ServerResets(next: Timestamp, frequency: String)
}

fn server_resets_decoder() -> Decoder(ServerResets) {
  use next <- decode.field("next", spacetraders_models.timestamp_decoder())
  use frequency <- decode.field("frequency", decode.string)
  decode.success(ServerResets(next:, frequency:))
}

pub type ServerAnnouncement {
  ServerAnnouncement(title: String, body: String)
}

fn announcement_decoder() -> Decoder(ServerAnnouncement) {
  use title <- decode.field("title", decode.string)
  use body <- decode.field("body", decode.string)
  decode.success(ServerAnnouncement(title:, body:))
}

pub type ServerLink {
  ServerLink(name: String, url: Uri)
}

fn server_link_decoder() -> Decoder(ServerLink) {
  use name <- decode.field("name", decode.string)
  use url <- decode.field("url", {
    use value <- decode.then(decode.string)
    case uri.parse(value) {
      Ok(time) -> decode.success(time)
      Error(Nil) -> decode.failure(uri.empty, "Uri")
    }
  })
  decode.success(ServerLink(name:, url:))
}

pub fn get_server_status_request() -> Request(BitArray) {
  get(NoAuth, "/")
}

pub fn get_server_status_response(
  response: Response(BitArray),
) -> Result(ServerStatus, ApiError) {
  case response.status {
    200 -> parse_response(response, server_status_decoder())
    _ -> parse_error_response(response)
  }
}

pub fn list_error_codes_request() -> Request(BitArray) {
  get(NoAuth, "/error-codes")
}

pub type ErrorCode {
  ErrorCode(code: Int, name: String)
}

pub fn list_error_codes_response(
  response: Response(BitArray),
) -> Result(List(ErrorCode), ApiError) {
  case response.status {
    200 ->
      parse_response(
        response,
        decode.field(
          "errorCodes",
          decode.list({
            use code <- decode.field("code", decode.int)
            use name <- decode.field("name", decode.string)
            decode.success(ErrorCode(code:, name:))
          }),
          decode.success,
        ),
      )
    _ -> parse_error_response(response)
  }
}

pub fn list_systems_request(
  page: Option(Int),
  limit: Option(Int),
) -> Request(BitArray) {
  get_page(NoAuth, "/systems", page, limit)
}

pub fn list_systems_response(
  response: Response(BitArray),
) -> Result(PagedData(List(System)), ApiError) {
  case response.status {
    200 ->
      parse_paged_data_response(
        response,
        decode.list(spacetraders_models.system_decoder()),
      )
    _ -> parse_error_response(response)
  }
}

pub fn get_system_request(system_symbol: SystemSymbol) -> Request(BitArray) {
  get(
    NoAuth,
    "/systems/" <> spacetraders_models.system_symbol_to_string(system_symbol),
  )
}

pub fn get_system_response(
  response: Response(BitArray),
) -> Result(System, ApiError) {
  case response.status {
    200 -> parse_data_response(response, spacetraders_models.system_decoder())
    _ -> parse_error_response(response)
  }
}

pub fn list_system_waypoints_request(
  system_symbol: SystemSymbol,
  page: Option(Int),
  limit: Option(Int),
  type_: Option(WaypointType),
  traits: List(WaypointTraitSymbol),
) -> Request(BitArray) {
  let query =
    list.map(traits, fn(trait) {
      #("traits", spacetraders_models.waypoint_trait_symbol_to_string(trait))
    })
  let query = case type_ {
    option.Some(type_) -> [
      #("type", spacetraders_models.waypoint_type_to_string(type_)),
      ..query
    ]
    option.None -> query
  }
  get_page_with_query(
    NoAuth,
    "/systems/"
      <> spacetraders_models.system_symbol_to_string(system_symbol)
      <> "/waypoints",
    page,
    limit,
    query,
  )
}

pub fn list_system_waypoints_response(
  response: Response(BitArray),
) -> Result(PagedData(List(Waypoint)), ApiError) {
  case response.status {
    200 ->
      parse_paged_data_response(
        response,
        decode.list(spacetraders_models.waypoint_decoder()),
      )
    _ -> parse_error_response(response)
  }
}

pub fn get_waypoint_request(
  system_symbol: SystemSymbol,
  waypoint_symbol: WaypointSymbol,
) -> Request(BitArray) {
  get(
    NoAuth,
    "/systems/"
      <> spacetraders_models.system_symbol_to_string(system_symbol)
      <> "/waypoints/"
      <> spacetraders_models.waypoint_symbol_to_string(waypoint_symbol),
  )
}

pub fn get_waypoint_response(
  response: Response(BitArray),
) -> Result(Waypoint, ApiError) {
  case response.status {
    200 -> parse_data_response(response, spacetraders_models.waypoint_decoder())
    _ -> parse_error_response(response)
  }
}

pub fn get_construction_site_request(
  system_symbol: SystemSymbol,
  waypoint_symbol: WaypointSymbol,
) -> Request(BitArray) {
  get(
    NoAuth,
    "/systems/"
      <> spacetraders_models.system_symbol_to_string(system_symbol)
      <> "/waypoints/"
      <> spacetraders_models.waypoint_symbol_to_string(waypoint_symbol)
      <> "/construction",
  )
}

pub fn get_construction_site_response(
  response: Response(BitArray),
) -> Result(WaypointConstruction, ApiError) {
  case response.status {
    200 ->
      parse_data_response(
        response,
        spacetraders_models.waypoint_construction_decoder(),
      )
    _ -> parse_error_response(response)
  }
}

pub type ConstructionSiteSupplied {
  ConstructionSiteSupplied(construction: WaypointConstruction, cargo: ShipCargo)
}

pub fn supply_construction_site_request(
  token: AgentToken,
  system_symbol: SystemSymbol,
  waypoint_symbol: WaypointSymbol,
  ship_symbol: ShipSymbol,
  trade_symbol: TradeSymbol,
  units: Int,
) -> Request(BitArray) {
  post_json(
    AgentAuth(token),
    "/systems/"
      <> spacetraders_models.system_symbol_to_string(system_symbol)
      <> "/waypoints/"
      <> spacetraders_models.waypoint_symbol_to_string(waypoint_symbol)
      <> "/construction/supply",
    json.object([
      #("shipSymbol", spacetraders_models.ship_symbol_to_json(ship_symbol)),
      #("tradeSymbol", spacetraders_models.trade_symbol_to_json(trade_symbol)),
      #("units", json.int(units)),
    ]),
  )
}

pub fn supply_construction_site_response(
  response: Response(BitArray),
) -> Result(ConstructionSiteSupplied, ApiError) {
  case response.status {
    201 ->
      parse_data_response(response, {
        use construction <- decode.field(
          "construction",
          spacetraders_models.waypoint_construction_decoder(),
        )
        use cargo <- decode.field(
          "cargo",
          spacetraders_models.ship_cargo_decoder(),
        )
        decode.success(ConstructionSiteSupplied(construction:, cargo:))
      })
    _ -> parse_error_response(response)
  }
}

pub fn get_market_request(
  system_symbol: SystemSymbol,
  waypoint_symbol: WaypointSymbol,
) -> Request(BitArray) {
  get(
    NoAuth,
    "/systems/"
      <> spacetraders_models.system_symbol_to_string(system_symbol)
      <> "/waypoints/"
      <> spacetraders_models.waypoint_symbol_to_string(waypoint_symbol)
      <> "/market",
  )
}

pub fn get_market_response(
  response: Response(BitArray),
) -> Result(Market, ApiError) {
  case response.status {
    200 -> parse_data_response(response, spacetraders_models.market_decoder())
    _ -> parse_error_response(response)
  }
}

pub fn get_jump_gate_request(
  system_symbol: SystemSymbol,
  waypoint_symbol: WaypointSymbol,
) -> Request(BitArray) {
  get(
    NoAuth,
    "/systems/"
      <> spacetraders_models.system_symbol_to_string(system_symbol)
      <> "/waypoints/"
      <> spacetraders_models.waypoint_symbol_to_string(waypoint_symbol)
      <> "/jump-gate",
  )
}

pub fn get_jump_gate_response(
  response: Response(BitArray),
) -> Result(JumpGate, ApiError) {
  case response.status {
    200 ->
      parse_data_response(response, spacetraders_models.jump_gate_decoder())
    _ -> parse_error_response(response)
  }
}

pub fn get_shipyard_request(
  system_symbol: SystemSymbol,
  waypoint_symbol: WaypointSymbol,
) -> Request(BitArray) {
  get(
    NoAuth,
    "/systems/"
      <> spacetraders_models.system_symbol_to_string(system_symbol)
      <> "/waypoints/"
      <> spacetraders_models.waypoint_symbol_to_string(waypoint_symbol)
      <> "/shipyard",
  )
}

pub fn get_shipyard_response(
  response: Response(BitArray),
) -> Result(Shipyard, ApiError) {
  case response.status {
    200 -> parse_data_response(response, spacetraders_models.shipyard_decoder())
    _ -> parse_error_response(response)
  }
}
