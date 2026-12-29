namespace BradFullwood.ForNAV.Tests;

// A temporary record would survive an AL error. Use ordinary test-only rows to observe rollback.
table 77609 "BJF Test Task"
{
    Access = Internal;
    Caption = 'Simulated Scheduling Request';
    DataClassification = SystemMetadata;
    InherentPermissions = rimdx;
    Extensible = false;

    fields
    {
        field(1; ID; Guid)
        {
            Caption = 'ID';
            ToolTip = 'Specifies the ID of one simulated task creation.';
        }
        field(2; "Buffer ID"; RecordId)
        {
            Caption = 'Buffer ID';
            ToolTip = 'Specifies the synthetic buffer passed to the scheduler.';
        }
    }

    keys
    {
        key(PK; ID) { Clustered = true; }
    }
}
