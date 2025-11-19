Module: dylan-user
Synopsis: Module and library definition for simple executable application

define library polling-echo-client
  use common-dylan;
  use io, import: { format-out };
end library;

define module polling-echo-client
  use common-dylan;
  use format-out;
end module;
