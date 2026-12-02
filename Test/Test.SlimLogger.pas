// ======================================================================
// Copyright (c) 2026 Waldemar Derr. All rights reserved.
//
// Licensed under the MIT license. See included LICENSE file for details.
// ======================================================================

unit Test.SlimLogger;

interface

uses

  System.Classes,
  System.SysUtils,

  DUnitX.TestFramework,

  Slim.Exec,
  Slim.List,
  Slim.Logger,
  Slim.Server;

type

  TMockSlimLogger = class(TInterfacedObject, ISlimLogger)
  private
    FLogContent: TStringList;
  public
    constructor Create;
    destructor  Destroy; override;
    procedure EnterList(const AList: TSlimList);
    procedure ExitList(const AList: TSlimList);
    procedure LogInstruction(const AInstruction: TSlimList);
    procedure LogResult(const AResult: TSlimList);
    procedure LogError(const ASource, AMessage: String);
    procedure LogEvent(const ACategory, AMessage: String);
    property  LogContent: TStringList read FLogContent;
  end;

  TTestableSlimServer = class(TSlimServer)
  public
    function ExecutePublic(AExecutor: TSlimExecutor; const ARequest: String): TSlimList;
  end;

  [TestFixture]
  TestSlimLogger = class
  private
    FContext   : TSlimStatementContext;
    FExecutor  : TSlimExecutor;
    FMockLogger: TMockSlimLogger;
    FServer    : TTestableSlimServer;
    function CallMySutFixture(const AMethodName: String): String;
  public
    [Setup]
    procedure Setup;
    [TearDown]
    procedure TearDown;
    [Test]
    procedure TestLoggingHook;
    /// <summary>
    ///   The reason of an ignore must stay out of the response, or FitNesse counts an exception.
    ///   The log is the only place left for it.
    /// </summary>
    [Test]
    procedure IgnoreReasonGoesToTheLogOnly;
    [Test]
    procedure IgnoreWithoutReasonLogsNoEvent;
  end;

implementation

uses

  Slim.Common,

  Test.SlimExec;

{ TMockSlimLogger }

constructor TMockSlimLogger.Create;
begin
  FLogContent := TStringList.Create;
end;

destructor TMockSlimLogger.Destroy;
begin
  FLogContent.Free;
  inherited;
end;

procedure TMockSlimLogger.EnterList(const AList: TSlimList);
begin
  FLogContent.Add('ENTER:' + IntToStr(AList.Count));
end;

procedure TMockSlimLogger.ExitList(const AList: TSlimList);
begin
  FLogContent.Add('EXIT');
end;

procedure TMockSlimLogger.LogInstruction(const AInstruction: TSlimList);
begin
  FLogContent.Add('INSTR:' + SlimListSerialize(AInstruction));
end;

procedure TMockSlimLogger.LogResult(const AResult: TSlimList);
begin
  FLogContent.Add('RESULT:' + SlimListSerialize(AResult));
end;

procedure TMockSlimLogger.LogError(const ASource, AMessage: String);
begin
  FLogContent.Add(Format('ERROR:%s:%s', [ASource, AMessage]));
end;

procedure TMockSlimLogger.LogEvent(const ACategory, AMessage: String);
begin
  FLogContent.Add(Format('EVENT:%s:%s', [ACategory, AMessage]));
end;

{ TTestableSlimServer }

function TTestableSlimServer.ExecutePublic(AExecutor: TSlimExecutor; const ARequest: String): TSlimList;
begin
  Result := inherited Execute(AExecutor, ARequest);
end;

{ TestSlimLogger }

procedure TestSlimLogger.Setup;
begin
  FServer := TTestableSlimServer.Create(nil);
  FMockLogger := TMockSlimLogger.Create;
  FContext := TSlimStatementContext.Create;
  FContext.InitMembers([
    TSlimStatementContext.TContextMember.cmInstances,
    TSlimStatementContext.TContextMember.cmLibInstances,
    TSlimStatementContext.TContextMember.cmResolver,
    TSlimStatementContext.TContextMember.cmSymbols,
    TSlimStatementContext.TContextMember.cmImportedNamespaces]);
  FExecutor := TSlimExecutor.Create(FContext);
end;

procedure TestSlimLogger.TearDown;
begin
  FExecutor.Free;
  FContext.Free;
  FServer.Free;
  FMockLogger := nil; 
end;

procedure TestSlimLogger.TestLoggingHook;
var
  ExpectedInstr1: String;
  ExpectedInstr2: String;
  List          : TSlimList;
  Request       : String;
begin
  FServer.Logger := FMockLogger;

  // Create a request with 2 valid instructions using MySutFixture (defined in Test.SlimExec)
  var Instr1: TSlimList := SlimList(['id1', 'make', 'inst1', 'MySutFixture']);
  var Instr2: TSlimList := SlimList(['id2', 'call', 'inst1', 'AnswerOfLife']);

  // Calculate expected strings BEFORE adding to list (ownership transfer) or freeing list
  ExpectedInstr1 := 'INSTR:' + SlimListSerialize(Instr1);
  ExpectedInstr2 := 'INSTR:' + SlimListSerialize(Instr2);

  List := SlimList([Instr1, Instr2]);
  try
    Request := SlimListSerialize(List);
  finally
    List.Free;
  end;

  List := FServer.ExecutePublic(FExecutor, Request);
  try
    Assert.AreEqual(2, List.Count, 'Should return results for 2 instructions');
    Assert.AreEqual('OK', TSlimList(List[0])[1].ToString, 'Make should return OK');
    Assert.AreEqual('~42', TSlimList(List[1])[1].ToString, 'AnswerOfLife should return ~42');
  finally
    List.Free;
  end;

  // Every instruction is followed by its result: a log that only shows what was
  // asked hides the cause of a failure.
  Assert.AreEqual(6, FMockLogger.LogContent.Count, 'Should have 6 log entries');
  Assert.AreEqual('ENTER:2', FMockLogger.LogContent[0]);
  Assert.AreEqual(ExpectedInstr1, FMockLogger.LogContent[1]);
  Assert.StartsWith('RESULT:', FMockLogger.LogContent[2]);
  Assert.Contains(FMockLogger.LogContent[2], 'OK');
  Assert.AreEqual(ExpectedInstr2, FMockLogger.LogContent[3]);
  Assert.StartsWith('RESULT:', FMockLogger.LogContent[4]);
  Assert.Contains(FMockLogger.LogContent[4], '42');
  Assert.AreEqual('EXIT', FMockLogger.LogContent[5]);
end;

/// <summary>
///   Makes a MySutFixture (defined in Test.SlimExec), calls AMethodName on it with the mock logger
///   attached and returns the response of that call.
/// </summary>
function TestSlimLogger.CallMySutFixture(const AMethodName: String): String;
var
  List   : TSlimList;
  Request: String;
begin
  FServer.Logger := FMockLogger;

  List := SlimList([
    SlimList(['id1', 'make', 'inst1', 'MySutFixture']),
    SlimList(['id2', 'call', 'inst1', AMethodName])]);
  try
    Request := SlimListSerialize(List);
  finally
    List.Free;
  end;

  List := FServer.ExecutePublic(FExecutor, Request);
  try
    Assert.AreEqual(2, List.Count, 'Should return results for 2 instructions');
    Result := TSlimList(List[1])[1].ToString;
  finally
    List.Free;
  end;
end;

procedure TestSlimLogger.IgnoreReasonGoesToTheLogOnly;
const
  BareTag = TSlimConsts.ExceptionResponse + ':IGNORE_ALL_TESTS:';
begin
  Assert.AreEqual(BareTag, CallMySutFixture('RaiseIgnoreAllTestsWithReason'));

  // Whole and unchanged, although the reason carries colons like the tag does
  Assert.AreNotEqual(-1, FMockLogger.LogContent.IndexOf('EVENT:Ignore:' + TSlimIgnoringFixture.Reason),
    'The log should name the reason of the ignore: ' + FMockLogger.LogContent.Text);
  for var Line: String in FMockLogger.LogContent do
  begin
    if Line.StartsWith('RESULT:') then
      Assert.IsFalse(Line.Contains(TSlimIgnoringFixture.Reason), 'The logged response should be the one FitNesse gets: ' + Line);
  end;
end;

procedure TestSlimLogger.IgnoreWithoutReasonLogsNoEvent;
const
  BareTag = TSlimConsts.ExceptionResponse + ':IGNORE_ALL_TESTS:';
begin
  Assert.AreEqual(BareTag, CallMySutFixture('RaiseIgnoreAllTestsException'));

  for var Line: String in FMockLogger.LogContent do
    Assert.IsFalse(Line.StartsWith('EVENT:'), 'An ignore without a reason has nothing to log: ' + Line);
end;

initialization

TDUnitX.RegisterTestFixture(TestSlimLogger);

end.

