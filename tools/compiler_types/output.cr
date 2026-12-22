require "json"

module CompilerTypes
  record InstanceVar, owner : String, name : String, type : String do
    include JSON::Serializable
  end

  record Call,
    path : String,
    line : Int32,
    column : Int32,
    name : String,
    types : Array(String) do
    include JSON::Serializable
  end

  record Output, instance_vars : Array(InstanceVar), calls : Array(Call) do
    include JSON::Serializable
  end
end
