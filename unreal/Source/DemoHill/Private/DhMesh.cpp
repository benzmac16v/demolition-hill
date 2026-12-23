// SPDX-License-Identifier: GPL-3.0-or-later
#include "DhMesh.h"

#include "Materials/MaterialInterface.h"
#include "ProceduralMeshComponent.h"

#include "DhConvert.h"

FDhMesh FDhMesh::From(const dh::game::MeshData& Mesh)
{
	FDhMesh Out;
	for (const dh::game::MeshData::Vertex& V : Mesh.vertices)
	{
		Out.Positions.Add(DhConvert::Position(V.position));
		Out.Normals.Add(DhConvert::Direction(V.normal));
		Out.UVs.Add(FVector2D(V.u, V.v));
		Out.Extra.Add(FVector2D(V.wall_right, V.wall_left));
		Out.Colors.Add(FLinearColor::White);
	}
	for (const std::uint32_t Index : Mesh.indices)
	{
		Out.Triangles.Add(static_cast<int32>(Index));
	}
	return Out;
}

FDhMesh FDhMesh::From(const std::vector<dh::game::Triangle>& Triangles)
{
	FDhMesh Out;
	for (const dh::game::Triangle& T : Triangles)
	{
		// These are thin sheets, solid from both sides: always show the top.
		dh::game::Vec3 Corners[] = {T.a, T.b, T.c};
		dh::game::Vec3 Normal = (T.b - T.a).cross(T.c - T.a).normalized();
		if (Normal.y < 0.0)
		{
			Swap(Corners[1], Corners[2]);
			Normal = -Normal;
		}
		for (const dh::game::Vec3& Corner : Corners)
		{
			Out.Triangles.Add(Out.Positions.Add(DhConvert::Position(Corner)));
			Out.Normals.Add(DhConvert::Direction(Normal));
			Out.UVs.Add(FVector2D(Corner.x, Corner.z));
			Out.Extra.Add(FVector2D::ZeroVector);
			Out.Colors.Add(FLinearColor::White);
		}
	}
	return Out;
}

FDhMesh FDhMesh::From(const dh::game::ModelPart& Part, const std::vector<dh::game::ModelPart::Bytes4>& Mask)
{
	FDhMesh Out;
	for (size_t i = 0; i < Part.positions.size(); ++i)
	{
		Out.Positions.Add(DhConvert::Position(Part.positions[i]));
		Out.Normals.Add(DhConvert::Direction(Part.normals[i]));
		Out.UVs.Add(FVector2D(Part.uvs[i][0], Part.uvs[i][1]));
		Out.Extra.Add(Mask.empty() ? FVector2D::ZeroVector : FVector2D(Mask[i][0] / 255.0, Mask[i][1] / 255.0));
		const dh::game::ModelPart::Bytes4& C = Part.colors[i];
		Out.Colors.Add(FLinearColor(C[0] / 255.0f, C[1] / 255.0f, C[2] / 255.0f, C[3] / 255.0f));
	}
	Out.Triangles.Append(Part.indices.data(), static_cast<int32>(Part.indices.size()));
	return Out;
}

void FDhMesh::AddTo(UProceduralMeshComponent& Component, UMaterialInterface* Material) const
{
	const int32 Section = Component.GetNumSections();
	Component.CreateMeshSection_LinearColor(Section, Positions, Triangles, Normals, UVs, Extra, {}, {}, Colors, {}, false);
	Component.SetMaterial(Section, Material);
}

void FDhMesh::Update(UProceduralMeshComponent& Component) const
{
	Component.UpdateMeshSection_LinearColor(0, Positions, Normals, UVs, Extra, {}, {}, Colors, {}, false);
}
